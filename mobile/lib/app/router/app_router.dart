import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/models/models.dart';
import '../../core/navigation/navigation.dart';
import '../../features/account/account_screen.dart';
import '../../features/auth/auth_controller.dart';
import '../../features/auth/auth_screens.dart';
import '../../features/campaigns/campaign_screens.dart';
import '../../features/discovery/favorites_screens.dart';
import '../../features/discovery/favorites_sync.dart';
import '../../features/discovery/map_screen.dart';
import '../../features/discovery/permissions.dart';
import '../../features/legal/legal_screens.dart';
import '../../features/merchant/campaign_form_screen.dart';
import '../../features/merchant/merchant_home.dart';
import '../../features/merchant/merchant_stats_screen.dart';
import '../../features/merchant/shop_and_subscription_screens.dart';
import '../../features/shops/shop_screens.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/double_back_exit.dart';
import '../splash_screen.dart';

final _rootKey = GlobalKey<NavigatorState>(debugLabel: 'root');

const _authPages = {'/login', '/register', '/register-merchant', '/forgot-password'};

/// Mobil uygulama (Müşteri + Esnaf) rotaları.
///  - Misafir / müşteri: alt menülü kampanya akışı
///  - Esnaf: /merchant/* (giriş yapmamış veya esnaf olmayan kullanıcı → /login)
final appRouterProvider = Provider<GoRouter>((ref) {
  final auth = ValueNotifier<AuthState>(ref.read(authControllerProvider));
  ref.listen<AuthState>(authControllerProvider, (_, next) => auth.value = next);
  ref.onDispose(auth.dispose);
  // E-postadaki şifre sıfırlama bağlantısı (deep link) → "Yeni şifre" ekranı
  final recovery = ValueNotifier<RecoveryState>(ref.read(passwordRecoveryProvider));
  ref.listen<RecoveryState>(passwordRecoveryProvider, (_, next) => recovery.value = next);
  ref.onDispose(recovery.dispose);
  String? shownRecoveryError; // aynı hata için yalnızca bir kez yönlendir (geri tuşu döngüye girmesin)

  return GoRouter(
    navigatorKey: _rootKey,
    initialLocation: '/',
    refreshListenable: Listenable.merge([auth, recovery]),
    redirect: (context, state) {
      final a = auth.value;
      final r = recovery.value;
      final loc = state.matchedLocation;

      // Bağlantı doğrulandıysa her şeyden önce yeni şifre belirlenir
      if (r.active) return loc == '/new-password' ? null : '/new-password';
      if (loc == '/new-password') return '/login';
      // Bağlantı geçersiz / süresi dolmuş → uyarıyla birlikte "Şifremi unuttum"
      if (r.error != null && r.error != shownRecoveryError && a.status != AuthStatus.unknown && !a.isLoggedIn) {
        shownRecoveryError = r.error;
        if (loc != '/forgot-password') return '/forgot-password';
      }

      // Oturum geri yüklenirken açılış ekranı
      if (a.status == AuthStatus.unknown) {
        return loc == '/splash' ? null : '/splash?from=${Uri.encodeComponent(state.uri.toString())}';
      }
      // Admin geçici şifre atadıysa önce yeni şifre belirlenmeli
      if (a.isLoggedIn && (a.user?.mustChangePassword ?? false)) {
        return loc == '/change-password' ? null : '/change-password';
      }
      if (loc == '/change-password' && !a.isLoggedIn) return '/login';

      // Güncel Kullanım Koşulları kabul edilmemişse (yöneticinin açtığı hesap / metin güncellemesi)
      if (a.isLoggedIn && !a.isAdmin && !(a.user?.termsAccepted ?? true)) {
        return loc == '/accept-terms' ? null : '/accept-terms';
      }
      if (loc == '/accept-terms') return a.isMerchant ? '/merchant/campaigns' : '/';

      if (loc == '/splash') {
        if (a.isMerchant) return '/merchant/campaigns';
        final from = state.uri.queryParameters['from'];
        return (from == null || from.startsWith('/splash')) ? '/' : from;
      }

      // Giriş yapmış müşteri aynı hesapla işletme başvurusu yapabilir
      final customerApplying = loc == '/register-merchant' && a.isLoggedIn && !a.isMerchant && !a.isAdmin;
      if (a.isLoggedIn && _authPages.contains(loc) && !customerApplying) {
        return a.isMerchant ? '/merchant/campaigns' : '/account';
      }
      // Esnaf olmayan biri (çıkış / hesap silme sonrası dahil) panelde kalamaz → ana sayfa
      if (loc.startsWith('/merchant') && !a.isMerchant) return '/';
      return null;
    },
    routes: [
      GoRoute(path: '/splash', builder: (_, __) => const SplashScreen()),

      // ---- Müşteri ----
      StatefulShellRoute.indexedStack(
        builder: (context, state, shell) => CustomerShell(shell: shell),
        branches: [
          StatefulShellBranch(routes: [GoRoute(path: '/', builder: (_, _) => const CampaignFeedScreen())]),
          StatefulShellBranch(routes: [GoRoute(path: '/map', builder: (_, _) => const MapScreen())]),
          StatefulShellBranch(routes: [GoRoute(path: '/shops', builder: (_, _) => const ShopListScreen())]),
          StatefulShellBranch(routes: [GoRoute(path: '/favorites', builder: (_, _) => const FavoritesScreen())]),
          StatefulShellBranch(routes: [GoRoute(path: '/account', builder: (_, _) => const AccountScreen())]),
        ],
      ),
      GoRoute(path: '/campaign/:id', builder: (_, s) => BackFallbackScope(child: CampaignDetailScreen(id: s.pathParameters['id']!))),
      GoRoute(
        path: '/shop/:id',
        builder: (_, s) => BackFallbackScope(fallback: '/shops', child: ShopProfileScreen(idOrSlug: s.pathParameters['id']!)),
      ),

      // ---- Yasal metinler, SSS, KVKK başvurusu (yönetim panelinden yönetilir) ----
      GoRoute(
        path: '/legal/:key',
        parentNavigatorKey: _rootKey,
        builder: (_, s) => BackFallbackScope(fallback: '/account', child: LegalDocScreen(docKey: s.pathParameters['key']!)),
      ),
      GoRoute(
        path: '/faq',
        parentNavigatorKey: _rootKey,
        builder:
            (_, s) => BackFallbackScope(
              fallback: '/account',
              child: FaqScreen(audience: s.uri.queryParameters['audience'] == 'merchants' ? 'merchants' : 'customers'),
            ),
      ),
      GoRoute(
        path: '/privacy-request',
        parentNavigatorKey: _rootKey,
        builder: (_, _) => const BackFallbackScope(fallback: '/account', child: PrivacyRequestScreen()),
      ),

      // ---- Fırsat alarmları (üyelik gerekmez) ----
      GoRoute(
        path: '/alerts',
        parentNavigatorKey: _rootKey,
        builder: (_, _) => const BackFallbackScope(fallback: '/favorites', child: AlertsScreen()),
      ),

      // ---- Giriş / kayıt ----
      GoRoute(path: '/login', builder: (_, __) => const LoginScreen()),
      GoRoute(path: '/register', builder: (_, __) => const RegisterScreen()),
      GoRoute(path: '/register-merchant', builder: (_, __) => const MerchantRegisterScreen()),
      GoRoute(
        path: '/forgot-password',
        builder: (_, s) => ForgotPasswordScreen(initialEmail: s.extra is String ? s.extra as String : null),
      ),
      GoRoute(path: '/change-password', builder: (_, __) => const ChangePasswordScreen()),
      GoRoute(path: '/new-password', builder: (_, __) => const NewPasswordScreen()),
      GoRoute(path: '/accept-terms', builder: (_, __) => const AcceptTermsScreen()),

      // ---- Esnaf paneli ----
      StatefulShellRoute.indexedStack(
        builder: (context, state, shell) => MerchantShell(shell: shell),
        branches: [
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/merchant/campaigns',
                builder: (_, __) => const MyCampaignsScreen(),
                routes: [
                  GoRoute(path: 'new', parentNavigatorKey: _rootKey, builder: (_, __) => const CampaignFormScreen()),
                  GoRoute(
                    path: ':id/edit',
                    parentNavigatorKey: _rootKey,
                    builder:
                        (_, s) => CampaignFormScreen(
                          campaignId: s.pathParameters['id'],
                          initial: s.extra is Campaign ? s.extra as Campaign : null,
                        ),
                  ),
                ],
              ),
            ],
          ),
          StatefulShellBranch(routes: [GoRoute(path: '/merchant/stats', builder: (_, __) => const MerchantStatsScreen())]),
          StatefulShellBranch(routes: [GoRoute(path: '/merchant/shop', builder: (_, __) => const ShopEditScreen())]),
          StatefulShellBranch(routes: [GoRoute(path: '/merchant/subscription', builder: (_, __) => const SubscriptionScreen())]),
        ],
      ),
    ],
  );
});

class CustomerShell extends ConsumerStatefulWidget {
  const CustomerShell({super.key, required this.shell});

  final StatefulNavigationShell shell;

  @override
  ConsumerState<CustomerShell> createState() => _CustomerShellState();
}

/// Uygulama öne gelince oturum bilgisi yenilenir: hesap esnafa çevrildiyse / yönetici rolü değiştirdiyse
/// kullanıcı uygulamayı kapatıp açmadan doğru panele yönlendirilir (giriş yapılmamışsa istek atılmaz).
class _CustomerShellState extends ConsumerState<CustomerShell> {
  late final AppLifecycleListener _lifecycle;

  StatefulNavigationShell get shell => widget.shell;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: () => ref.read(authControllerProvider.notifier).refreshMe());
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) askNotificationsOnFirstOpen(context, ref);
    });
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(favoritesSyncProvider); // üye girişinde kaydedilenler ve takipler hesapla eşitlenir
    // Hesap esnafa çevrildiği an (onay / sunucu düzeltmesi) esnaf paneline geç.
    // "Müşteri görünümü"ndeki esnaf etkilenmez: yalnızca rol değişiminde çalışır.
    ref.listen<AuthState>(authControllerProvider, (prev, next) {
      if (prev != null && prev.isLoggedIn && !prev.isMerchant && next.isMerchant) context.go('/merchant/campaigns');
    });
    return DoubleBackToExit(
      shell: shell,
      child: Scaffold(
        body: shell,
        bottomNavigationBar: AppBottomNav(
          index: shell.currentIndex,
          onTap: (i) => shell.goBranch(i, initialLocation: i == shell.currentIndex),
          items: const [
            AppNavItem(icon: LucideIcons.compass, label: 'Keşfet'),
            AppNavItem(icon: LucideIcons.mapPinned, label: 'Harita'),
            AppNavItem(icon: LucideIcons.store, label: 'Esnaflar'),
            AppNavItem(icon: LucideIcons.heart, activeIcon: Icons.favorite_rounded, label: 'Favoriler'),
            AppNavItem(icon: LucideIcons.circleUserRound, label: 'Hesabım'),
          ],
        ),
      ),
    );
  }
}
