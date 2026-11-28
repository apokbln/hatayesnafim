import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/models/models.dart';
import '../../features/account/account_screen.dart';
import '../../features/auth/auth_controller.dart';
import '../../features/auth/auth_screens.dart';
import '../../features/campaigns/campaign_screens.dart';
import '../../features/merchant/campaign_form_screen.dart';
import '../../features/merchant/merchant_home.dart';
import '../../features/merchant/merchant_stats_screen.dart';
import '../../features/merchant/shop_and_subscription_screens.dart';
import '../../features/shops/shop_screens.dart';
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

  return GoRouter(
    navigatorKey: _rootKey,
    initialLocation: '/',
    refreshListenable: auth,
    redirect: (context, state) {
      final a = auth.value;
      final loc = state.matchedLocation;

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

      if (a.isLoggedIn && _authPages.contains(loc)) {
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
          StatefulShellBranch(routes: [GoRoute(path: '/', builder: (_, __) => const CampaignFeedScreen())]),
          StatefulShellBranch(routes: [GoRoute(path: '/shops', builder: (_, __) => const ShopListScreen())]),
          StatefulShellBranch(routes: [GoRoute(path: '/account', builder: (_, __) => const AccountScreen())]),
        ],
      ),
      GoRoute(path: '/campaign/:id', builder: (_, s) => CampaignDetailScreen(id: s.pathParameters['id']!)),
      GoRoute(path: '/shop/:id', builder: (_, s) => ShopProfileScreen(idOrSlug: s.pathParameters['id']!)),

      // ---- Giriş / kayıt ----
      GoRoute(path: '/login', builder: (_, __) => const LoginScreen()),
      GoRoute(path: '/register', builder: (_, __) => const RegisterScreen()),
      GoRoute(path: '/register-merchant', builder: (_, __) => const MerchantRegisterScreen()),
      GoRoute(path: '/forgot-password', builder: (_, s) => ForgotPasswordScreen(initialEmail: s.extra is String ? s.extra as String : null)),
      GoRoute(path: '/change-password', builder: (_, __) => const ChangePasswordScreen()),
      GoRoute(path: '/accept-terms', builder: (_, __) => const AcceptTermsScreen()),

      // ---- Esnaf paneli ----
      StatefulShellRoute.indexedStack(
        builder: (context, state, shell) => MerchantShell(shell: shell),
        branches: [
          StatefulShellBranch(routes: [
            GoRoute(
              path: '/merchant/campaigns',
              builder: (_, __) => const MyCampaignsScreen(),
              routes: [
                GoRoute(
                  path: 'new',
                  parentNavigatorKey: _rootKey,
                  builder: (_, __) => const CampaignFormScreen(),
                ),
                GoRoute(
                  path: ':id/edit',
                  parentNavigatorKey: _rootKey,
                  builder: (_, s) => CampaignFormScreen(
                    campaignId: s.pathParameters['id'],
                    initial: s.extra is Campaign ? s.extra as Campaign : null,
                  ),
                ),
              ],
            ),
          ]),
          StatefulShellBranch(routes: [GoRoute(path: '/merchant/stats', builder: (_, __) => const MerchantStatsScreen())]),
          StatefulShellBranch(routes: [GoRoute(path: '/merchant/shop', builder: (_, __) => const ShopEditScreen())]),
          StatefulShellBranch(routes: [GoRoute(path: '/merchant/subscription', builder: (_, __) => const SubscriptionScreen())]),
        ],
      ),
    ],
  );
});

class CustomerShell extends StatelessWidget {
  const CustomerShell({super.key, required this.shell});

  final StatefulNavigationShell shell;

  @override
  Widget build(BuildContext context) {
    return DoubleBackToExit(
      shell: shell,
      child: Scaffold(
      body: shell,
      bottomNavigationBar: NavigationBar(
        selectedIndex: shell.currentIndex,
        onDestinationSelected: (i) => shell.goBranch(i, initialLocation: i == shell.currentIndex),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.local_offer_outlined), selectedIcon: Icon(Icons.local_offer), label: 'Kampanyalar'),
          NavigationDestination(icon: Icon(Icons.storefront_outlined), selectedIcon: Icon(Icons.storefront), label: 'Esnaflar'),
          NavigationDestination(icon: Icon(Icons.person_outline), selectedIcon: Icon(Icons.person), label: 'Hesabım'),
        ],
      ),
      ),
    );
  }
}
