import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../features/admin/admin_notifications_screen.dart';
import '../../features/admin/admin_other_screens.dart';
import '../../features/admin/admin_shell.dart';
import '../../features/admin/admin_shop_screens.dart';
import '../../features/auth/auth_controller.dart';
import '../../features/auth/auth_screens.dart';
import '../splash_screen.dart';

/// Web admin paneli rotaları — sadece admin rolü erişebilir.
final adminRouterProvider = Provider<GoRouter>((ref) {
  final auth = ValueNotifier<AuthState>(ref.read(authControllerProvider));
  ref.listen<AuthState>(authControllerProvider, (_, next) => auth.value = next);
  ref.onDispose(auth.dispose);

  return GoRouter(
    initialLocation: '/',
    refreshListenable: auth,
    redirect: (context, state) {
      final a = auth.value;
      final loc = state.matchedLocation;
      if (a.status == AuthStatus.unknown) return loc == '/splash' ? null : '/splash';
      if (!a.isAdmin) return loc == '/login' ? null : '/login';
      // Başka bir admin geçici şifre atadıysa önce yeni şifre belirlenmeli
      if (a.user?.mustChangePassword ?? false) return loc == '/password' ? null : '/password';
      if (loc == '/login' || loc == '/splash') return '/';
      return null;
    },
    routes: [
      GoRoute(path: '/splash', builder: (_, __) => const SplashScreen()),
      GoRoute(path: '/login', builder: (_, __) => const AdminLoginScreen()),
      ShellRoute(
        builder: (context, state, child) => AdminShell(location: state.uri.path, child: child),
        routes: [
          GoRoute(path: '/', builder: (_, __) => const AdminDashboardScreen()),
          GoRoute(
            path: '/shops',
            builder: (_, s) => AdminShopsScreen(
              initialStatus: s.uri.queryParameters['status'],
              initialSubscription: s.uri.queryParameters['subscription'],
            ),
          ),
          GoRoute(path: '/shops/:id', builder: (_, s) => AdminShopDetailScreen(id: s.pathParameters['id']!)),
          GoRoute(path: '/campaigns', builder: (_, s) => AdminCampaignsScreen(shopId: s.uri.queryParameters['shopId'])),
          GoRoute(path: '/reports', builder: (_, __) => const AdminReportsScreen()),
          GoRoute(path: '/errors', builder: (_, __) => const AdminErrorsScreen()),
          GoRoute(path: '/users', builder: (_, __) => const AdminUsersScreen()),
          GoRoute(path: '/payments', builder: (_, __) => const AdminPaymentsScreen()),
          GoRoute(path: '/notifications', builder: (_, __) => const AdminNotificationsScreen()),
          GoRoute(
            path: '/password',
            builder: (context, __) => ChangePasswordScreen(leading: isAdminCompact(context) ? const AdminMenuButton() : null),
          ),
        ],
      ),
    ],
  );
});
