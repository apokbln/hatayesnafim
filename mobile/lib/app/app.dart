import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/storage/prefs.dart';
import 'theme/app_theme.dart';

/// Sayfa bağlamı olmadan SnackBar göstermek için (ör. uygulama açıkken gelen push bildirimi)
final rootMessengerKey = GlobalKey<ScaffoldMessengerState>();

// ---------------------------------------------------------------------------
// Tema modu (sistem / açık / koyu) — cihazda hatırlanır
// ---------------------------------------------------------------------------

class ThemeModeController extends Notifier<ThemeMode> {
  @override
  ThemeMode build() => switch (ref.watch(sharedPrefsProvider).getString(PrefKeys.themeMode)) {
    'light' => ThemeMode.light,
    'dark' => ThemeMode.dark,
    _ => ThemeMode.system,
  };

  void set(ThemeMode mode) {
    if (mode == state) return;
    ref.read(sharedPrefsProvider).setString(PrefKeys.themeMode, mode.name);
    state = mode;
  }
}

final themeModeProvider = NotifierProvider<ThemeModeController, ThemeMode>(ThemeModeController.new);

/// Mobil uygulamanın MaterialApp kabuğu (yönetim paneli ayrı: admin-panel/ React projesi)
class HatayApp extends ConsumerStatefulWidget {
  const HatayApp({super.key, required this.title, required this.routerProvider, this.gate});

  final String title;
  final Provider<GoRouter> routerProvider;

  /// Mobil uygulama: bakım modu / zorunlu güncelleme ekranı (yönlendiricinin üstünde)
  final Widget Function(Widget child)? gate;

  @override
  ConsumerState<HatayApp> createState() => _HatayAppState();
}

class _HatayAppState extends ConsumerState<HatayApp> {
  // ThemeData bir kez oluşturulur (her build'de yeniden kurulmaz)
  static final _light = AppTheme.light();
  static final _dark = AppTheme.dark();

  /// Palet değişince tüm elemanlar bir kez yeniden çizilir (const widget'lar dahil).
  /// Yalnızca tema değiştiğinde çalışır; normal kullanımda maliyeti yoktur.
  void _rebuildAll() {
    void mark(Element e) {
      e.markNeedsBuild();
      e.visitChildren(mark);
    }

    if (mounted) (context as Element).visitChildren(mark);
  }

  @override
  Widget build(BuildContext context) {
    final mode = ref.watch(themeModeProvider);
    final dark = mode == ThemeMode.dark || (mode == ThemeMode.system && MediaQuery.platformBrightnessOf(context) == Brightness.dark);
    if (AppColors.apply(dark)) WidgetsBinding.instance.addPostFrameCallback((_) => _rebuildAll());

    return MaterialApp.router(
      title: widget.title,
      debugShowCheckedModeBanner: false,
      scaffoldMessengerKey: rootMessengerKey,
      theme: _light,
      darkTheme: _dark,
      themeMode: dark ? ThemeMode.dark : ThemeMode.light,
      themeAnimationDuration: Duration.zero, // palet anında değişir; ara renk karesi oluşmaz
      routerConfig: ref.watch(widget.routerProvider),
      // Telefonun yazı boyutu çok büyük ayarlıysa taşmaları önlemek için ölçek sınırlanır
      builder: (context, child) {
        final mq = MediaQuery.of(context);
        final content = child ?? const SizedBox.shrink();
        return AnnotatedRegion<SystemUiOverlayStyle>(
          value: systemBarsFor(AppColors.palette),
          child: MediaQuery(
            data: mq.copyWith(textScaler: mq.textScaler.clamp(minScaleFactor: 1.0, maxScaleFactor: 1.2)),
            child: widget.gate != null ? widget.gate!(content) : content,
          ),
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
