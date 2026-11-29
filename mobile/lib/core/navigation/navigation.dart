import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../features/auth/auth_controller.dart';

/// Alt menüdeki sekme kökleri: bunlara `go` ile gidilir (sekme seçilir).
/// Diğer tüm sayfalar (detay, alarm, SSS, yasal metin…) mevcut sayfanın üstüne `push` ile açılır;
/// böylece kullanıcı her zaman geri dönebilir.
const _tabRoots = {
  '/',
  '/map',
  '/shops',
  '/favorites',
  '/account',
  '/merchant/campaigns',
  '/merchant/stats',
  '/merchant/shop',
  '/merchant/subscription',
};

bool isTabRoot(String route) => _tabRoots.contains(Uri.tryParse(route)?.path ?? route);

/// Uygulama içi bağlantı (banner, duyuru, bildirim): sekmeyse seç, değilse üstüne aç
void openAppRoute(GoRouter router, String route) {
  if (!route.startsWith('/')) return;
  if (isTabRoot(route)) {
    router.go(route);
  } else {
    router.push(route);
  }
}

/// Geri: yığında sayfa varsa döner. Yoksa (bildirim / e-posta bağlantısıyla doğrudan açıldıysa)
/// kullanıcıyı ekranda mahsur bırakmak yerine mantıklı üst sayfaya götürür.
void goBack(BuildContext context, WidgetRef ref, {String? fallback}) {
  if (context.canPop()) {
    context.pop();
    return;
  }
  final merchant = ref.read(authControllerProvider).isMerchant;
  context.go(merchant ? '/merchant/campaigns' : (fallback ?? '/'));
}

/// AppBar geri butonu: her durumda görünür ve çalışır (bkz. [goBack]).
/// Simge temadaki geri simgesidir (Lucide ok).
class AppBackButton extends ConsumerWidget {
  const AppBackButton({super.key, this.fallback});

  /// Müşteri için geri dönülecek sayfa (esnaf her zaman kampanyalarına döner)
  final String? fallback;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return IconButton(
      icon: const BackButtonIcon(),
      tooltip: MaterialLocalizations.of(context).backButtonTooltip,
      onPressed: () => goBack(context, ref, fallback: fallback),
    );
  }
}

/// Android sistem geri tuşu da aynı davranışı izlesin: dönülecek sayfa yoksa uygulamadan çıkmak yerine üst sayfa
class BackFallbackScope extends ConsumerWidget {
  const BackFallbackScope({super.key, required this.child, this.fallback});

  final Widget child;
  final String? fallback;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final canPop = context.canPop();
    return PopScope(
      canPop: canPop,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) goBack(context, ref, fallback: fallback);
      },
      child: child,
    );
  }
}
