import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'theme/app_theme.dart';

/// Sayfa bağlamı olmadan SnackBar göstermek için (ör. uygulama açıkken gelen push bildirimi)
final rootMessengerKey = GlobalKey<ScaffoldMessengerState>();

/// Mobil uygulamanın MaterialApp kabuğu (yönetim paneli ayrı: admin-panel/ React projesi)
class HatayApp extends ConsumerWidget {
  const HatayApp({super.key, required this.title, required this.routerProvider, this.gate});

  final String title;
  final Provider<GoRouter> routerProvider;

  /// Mobil uygulama: bakım modu / zorunlu güncelleme ekranı (yönlendiricinin üstünde)
  final Widget Function(Widget child)? gate;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return MaterialApp.router(
      title: title,
      debugShowCheckedModeBanner: false,
      scaffoldMessengerKey: rootMessengerKey,
      theme: AppTheme.light(),
      routerConfig: ref.watch(routerProvider),
      // Telefonun yazı boyutu çok büyük ayarlıysa taşmaları önlemek için ölçek sınırlanır
      builder: (context, child) {
        final mq = MediaQuery.of(context);
        return MediaQuery(
          data: mq.copyWith(textScaler: mq.textScaler.clamp(minScaleFactor: 1.0, maxScaleFactor: 1.2)),
          child: gate != null ? gate!(child ?? const SizedBox.shrink()) : (child ?? const SizedBox.shrink()),
        );
      },
      locale: const Locale('tr', 'TR'),
      supportedLocales: const [Locale('tr', 'TR')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
    );
  }
}
