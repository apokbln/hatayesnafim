import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

/// Renk paleti (açık / koyu). Bileşenler `AppColors.x` ile okur.
///
/// Tema değişince [AppColors.apply] paleti değiştirir ve uygulama ağacı bir kez yeniden çizilir
/// (bkz. HatayApp). Böylece yüzlerce widget'a BuildContext taşımadan koyu tema desteklenir ve
/// normal çalışmada hiçbir ek maliyet yoktur (tek bir alan okuması).
class AppPalette {
  const AppPalette({
    required this.dark,
    required this.brand,
    required this.brandDark,
    required this.brandSoft,
    required this.cream,
    required this.surface,
    required this.surfaceAlt,
    required this.ink,
    required this.inkSoft,
    required this.line,
    required this.pistachio,
    required this.pistachioSoft,
    required this.urgent,
    required this.warning,
    required this.danger,
    required this.info,
    required this.flash,
    required this.sponsored,
    required this.skeleton,
    required this.skeletonHighlight,
    required this.shadow,
  });

  final bool dark;
  final Color brand;
  final Color brandDark;
  final Color brandSoft;
  final Color cream;
  final Color surface;
  final Color surfaceAlt;
  final Color ink;
  final Color inkSoft;
  final Color line;
  final Color pistachio;
  final Color pistachioSoft;
  final Color urgent;
  final Color warning;
  final Color danger;
  final Color info;
  final Color flash;
  final Color sponsored;
  final Color skeleton;
  final Color skeletonHighlight;
  final Color shadow;

  static const light = AppPalette(
    dark: false,
    brand: Color(0xFFD4501A), // ikon turuncusu; beyaz yazıyla okunabilir
    brandDark: Color(0xFFA83C11),
    brandSoft: Color(0xFFFFF1EA),
    cream: Color(0xFFF5F6F8),
    surface: Colors.white,
    surfaceAlt: Color(0xFFEFF1F4),
    ink: Color(0xFF13161A),
    inkSoft: Color(0xFF687080),
    line: Color(0xFFE6E8EC),
    pistachio: Color(0xFF138A43),
    pistachioSoft: Color(0xFFE5F6EC),
    urgent: Color(0xFFE02424),
    warning: Color(0xFFD97706),
    danger: Color(0xFFDC2626),
    info: Color(0xFF2563EB),
    flash: Color(0xFF7C3AED),
    sponsored: Color(0xFF7C3AED),
    skeleton: Color(0xFFE9ECF0),
    skeletonHighlight: Color(0xFFF7F8FA),
    shadow: Color(0x14101828),
  );

  static const darkPalette = AppPalette(
    dark: true,
    brand: Color(0xFFF26A2E),
    brandDark: Color(0xFFD4501A),
    brandSoft: Color(0xFF2C1D16),
    cream: Color(0xFF0D0F12),
    surface: Color(0xFF171A1F),
    surfaceAlt: Color(0xFF20242B),
    ink: Color(0xFFF2F4F7),
    inkSoft: Color(0xFF9AA3B0),
    line: Color(0xFF2A2F37),
    pistachio: Color(0xFF22A355),
    pistachioSoft: Color(0xFF14291D),
    urgent: Color(0xFFF05252),
    warning: Color(0xFFF59E0B),
    danger: Color(0xFFF05252),
    info: Color(0xFF60A5FA),
    flash: Color(0xFFA78BFA),
    sponsored: Color(0xFFA78BFA),
    skeleton: Color(0xFF1E2228),
    skeletonHighlight: Color(0xFF2A2F37),
    shadow: Color(0x66000000),
  );
}

class AppColors {
  static AppPalette _p = AppPalette.light;

  static AppPalette get palette => _p;
  static bool get isDark => _p.dark;

  /// Paleti değiştirir; değiştiyse true döner (çağıran ağacı yeniden çizdirir)
  static bool apply(bool dark) {
    final next = dark ? AppPalette.darkPalette : AppPalette.light;
    if (identical(next, _p)) return false;
    _p = next;
    return true;
  }

  // Vurgu (marka)
  static Color get brand => _p.brand;
  static Color get brandDark => _p.brandDark;
  static const splash = Color(0xFFE85D13); // açılış ekranı: ikondaki parlak turuncu
  static Color get brandSoft => _p.brandSoft;
  static Color get pistachio => _p.pistachio;
  static Color get pistachioSoft => _p.pistachioSoft;

  // Zemin ve yazı
  static Color get cream => _p.cream;
  static Color get surface => _p.surface;
  static Color get surfaceAlt => _p.surfaceAlt;
  static Color get ink => _p.ink;
  static Color get inkSoft => _p.inkSoft;
  static Color get line => _p.line;

  // Durum
  static Color get success => _p.pistachio;
  static Color get urgent => _p.urgent;
  static Color get warning => _p.warning;
  static Color get danger => _p.danger;
  static Color get info => _p.info;
  static Color get muted => _p.inkSoft;
  static Color get flash => _p.flash;
  static Color get sponsored => _p.sponsored;
  static Color get skeleton => _p.skeleton;
  static Color get skeletonHighlight => _p.skeletonHighlight;

  /// Marka geçişi (ana buton, rozet, öne çıkan kartlar)
  static LinearGradient get brandGradient => LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: _p.dark ? const [Color(0xFFFF8A3D), Color(0xFFE2531F)] : const [Color(0xFFF26B1D), Color(0xFFC9431A)],
  );

  /// Anlık fırsat geçişi (mor → pembe): indirim turuncusundan ve aciliyet kırmızısından ayrışır
  static const flashGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xFF7C3AED), Color(0xFFDB2777)],
  );
}

class AppRadius {
  static const xs = 8.0;
  static const sm = 12.0;
  static const md = 16.0;
  static const lg = 22.0;
  static const xl = 28.0;
  static const pill = 999.0;
}

/// Kartlarda kullanılan yumuşak gölge (koyu temada kenarlık öne çıkar, gölge koyulaşır)
List<BoxShadow> get kSoftShadow => [BoxShadow(color: AppColors.palette.shadow, blurRadius: 18, offset: const Offset(0, 6))];

/// Daha belirgin gölge (yüzen alt bar, harita kartı)
List<BoxShadow> get kLiftShadow => [BoxShadow(color: AppColors.palette.shadow, blurRadius: 28, offset: const Offset(0, 10))];

class AppTheme {
  static ThemeData light() => _build(AppPalette.light);
  static ThemeData dark() => _build(AppPalette.darkPalette);

  static TextTheme _text(TextTheme base, Color ink) {
    final t = GoogleFonts.plusJakartaSansTextTheme(base).apply(bodyColor: ink, displayColor: ink);
    return t.copyWith(
      headlineLarge: t.headlineLarge?.copyWith(fontWeight: FontWeight.w800, letterSpacing: -0.8),
      headlineMedium: t.headlineMedium?.copyWith(fontWeight: FontWeight.w800, letterSpacing: -0.6),
      headlineSmall: t.headlineSmall?.copyWith(fontWeight: FontWeight.w800, letterSpacing: -0.5),
      titleLarge: t.titleLarge?.copyWith(fontWeight: FontWeight.w800, letterSpacing: -0.3),
      titleMedium: t.titleMedium?.copyWith(fontWeight: FontWeight.w700, letterSpacing: -0.2),
      titleSmall: t.titleSmall?.copyWith(fontWeight: FontWeight.w700),
      labelLarge: t.labelLarge?.copyWith(fontWeight: FontWeight.w700),
      bodyMedium: t.bodyMedium?.copyWith(height: 1.4),
    );
  }

  static ThemeData _build(AppPalette p) {
    // Şema paletten AÇIKÇA kurulur: seed'den türeyen ve iki temada uyumsuz kalan ara tonlar
    // (tonal buton, FAB, menü, tarih seçici zemini vb.) olmaz.
    final onInk = p.dark ? p.cream : Colors.white;
    final scheme = ColorScheme.fromSeed(seedColor: p.brand, brightness: p.dark ? Brightness.dark : Brightness.light).copyWith(
      primary: p.brand,
      onPrimary: Colors.white,
      primaryContainer: p.brandSoft,
      onPrimaryContainer: p.brand,
      secondary: p.ink,
      onSecondary: onInk,
      secondaryContainer: p.surfaceAlt,
      onSecondaryContainer: p.ink,
      tertiary: p.flash,
      onTertiary: Colors.white,
      tertiaryContainer: p.flash.withValues(alpha: 0.14),
      onTertiaryContainer: p.flash,
      surface: p.surface,
      onSurface: p.ink,
      onSurfaceVariant: p.inkSoft,
      surfaceDim: p.cream,
      surfaceBright: p.surface,
      surfaceContainerLowest: p.surface,
      surfaceContainerLow: p.surface,
      surfaceContainer: p.surface,
      surfaceContainerHigh: p.surfaceAlt,
      surfaceContainerHighest: p.surfaceAlt,
      inverseSurface: p.ink,
      onInverseSurface: onInk,
      inversePrimary: p.brandSoft,
      error: p.danger,
      onError: Colors.white,
      errorContainer: p.danger.withValues(alpha: 0.12),
      onErrorContainer: p.danger,
      outline: p.line,
      outlineVariant: p.line,
      shadow: Colors.black,
      scrim: Colors.black54,
      surfaceTint: Colors.transparent,
    );

    final base = ThemeData(useMaterial3: true, colorScheme: scheme, brightness: scheme.brightness);
    final text = _text(base.textTheme, p.ink);
    final font = GoogleFonts.plusJakartaSans;

    OutlineInputBorder border(Color c, [double w = 1]) =>
        OutlineInputBorder(borderRadius: BorderRadius.circular(AppRadius.md), borderSide: BorderSide(color: c, width: w));

    return base.copyWith(
      textTheme: text,
      scaffoldBackgroundColor: p.cream,
      canvasColor: p.cream,
      splashFactory: InkSparkle.splashFactory,
      dividerTheme: DividerThemeData(color: p.line, thickness: 1, space: 1),
      appBarTheme: AppBarTheme(
        backgroundColor: p.cream,
        foregroundColor: p.ink,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        systemOverlayStyle: systemBarsFor(p),
        titleTextStyle: font(color: p.ink, fontSize: 20, fontWeight: FontWeight.w800, letterSpacing: -0.3),
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        color: p.surface,
        surfaceTintColor: Colors.transparent,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.lg), side: BorderSide(color: p.line)),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: p.surface,
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
        hintStyle: TextStyle(color: p.inkSoft),
        labelStyle: TextStyle(color: p.inkSoft),
        border: border(p.line),
        enabledBorder: border(p.line),
        focusedBorder: border(p.brand, 1.6),
        errorBorder: border(p.danger),
        focusedErrorBorder: border(p.danger, 1.6),
      ),
      chipTheme: ChipThemeData(
        // Seçili çip: koyu zemin + zıt yazı (iki temada da okunur)
        color: WidgetStateProperty.resolveWith((st) => st.contains(WidgetState.selected) ? p.ink : p.surface),
        side: BorderSide(color: p.line),
        labelStyle: font(
          fontWeight: FontWeight.w700,
          fontSize: 13.5,
          color: WidgetStateColor.resolveWith((st) => st.contains(WidgetState.selected) ? onInk : p.ink),
        ),
        secondaryLabelStyle: font(fontWeight: FontWeight.w700, fontSize: 13.5, color: onInk),
        iconTheme: IconThemeData(color: p.inkSoft, size: 16),
        checkmarkColor: onInk,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.pill)),
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
        showCheckmark: false,
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(0, 52),
          backgroundColor: p.brand,
          foregroundColor: Colors.white,
          disabledBackgroundColor: p.surfaceAlt,
          textStyle: font(fontWeight: FontWeight.w800, fontSize: 15),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.md)),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(0, 52),
          foregroundColor: p.ink,
          side: BorderSide(color: p.line, width: 1.4),
          textStyle: font(fontWeight: FontWeight.w800, fontSize: 15),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.md)),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(foregroundColor: p.brand, textStyle: font(fontWeight: FontWeight.w800)),
      ),
      iconButtonTheme: IconButtonThemeData(style: IconButton.styleFrom(foregroundColor: p.ink)),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: SegmentedButton.styleFrom(
          backgroundColor: p.surface,
          selectedBackgroundColor: p.ink,
          selectedForegroundColor: p.dark ? p.cream : Colors.white,
          foregroundColor: p.ink,
          side: BorderSide(color: p.line),
          textStyle: font(fontWeight: FontWeight.w700),
        ),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? Colors.white : p.inkSoft),
        trackColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? p.brand : p.surfaceAlt),
        trackOutlineColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? p.brand : p.line),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: p.surface,
        surfaceTintColor: Colors.transparent,
        indicatorColor: p.brandSoft,
        elevation: 0,
        height: 66,
        labelTextStyle: WidgetStateProperty.resolveWith(
          (states) => font(
            fontSize: 11.5,
            fontWeight: states.contains(WidgetState.selected) ? FontWeight.w800 : FontWeight.w600,
            color: states.contains(WidgetState.selected) ? p.ink : p.inkSoft,
          ),
        ),
        iconTheme: WidgetStateProperty.resolveWith(
          (states) => IconThemeData(color: states.contains(WidgetState.selected) ? p.brand : p.inkSoft),
        ),
      ),
      // Sekmeler: kapsül gösterge (alt çizgi yerine), seçili sekme koyu zemin + zıt yazı
      tabBarTheme: TabBarThemeData(
        labelColor: onInk,
        unselectedLabelColor: p.inkSoft,
        indicator: BoxDecoration(color: p.ink, borderRadius: BorderRadius.circular(AppRadius.pill)),
        indicatorSize: TabBarIndicatorSize.tab,
        dividerHeight: 0,
        overlayColor: const WidgetStatePropertyAll(Colors.transparent),
        splashFactory: NoSplash.splashFactory,
        labelPadding: const EdgeInsets.symmetric(horizontal: 18),
        labelStyle: font(fontWeight: FontWeight.w800, fontSize: 13.5),
        unselectedLabelStyle: font(fontWeight: FontWeight.w600, fontSize: 13.5),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: p.cream,
        surfaceTintColor: Colors.transparent,
        dragHandleColor: p.line,
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadius.xl))),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: p.surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.lg)),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: p.surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.md)),
        textStyle: font(color: p.ink, fontWeight: FontWeight.w600),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: p.dark ? p.surfaceAlt : p.ink,
        contentTextStyle: font(color: p.dark ? p.ink : Colors.white, fontWeight: FontWeight.w600),
        actionTextColor: p.dark ? p.brand : const Color(0xFFFFB38A),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.md)),
      ),
      listTileTheme: ListTileThemeData(iconColor: p.inkSoft, textColor: p.ink),
      progressIndicatorTheme: ProgressIndicatorThemeData(color: p.brand, linearTrackColor: p.surfaceAlt, circularTrackColor: Colors.transparent),
      iconTheme: IconThemeData(color: p.ink, size: 22),
      // Geri tuşu da Lucide (uygulamanın geri kalanıyla aynı çizgi dili)
      actionIconTheme: ActionIconThemeData(
        backButtonIconBuilder: (_) => const Icon(_LucideBack.icon),
        closeButtonIconBuilder: (_) => const Icon(_LucideBack.close),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: p.brand,
        foregroundColor: Colors.white,
        elevation: 2,
        highlightElevation: 4,
        extendedTextStyle: font(fontWeight: FontWeight.w800, fontSize: 15),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.lg)),
      ),
      checkboxTheme: CheckboxThemeData(
        fillColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? p.brand : Colors.transparent),
        checkColor: const WidgetStatePropertyAll(Colors.white),
        side: BorderSide(color: p.inkSoft, width: 1.6),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
      ),
      radioTheme: RadioThemeData(fillColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? p.brand : p.inkSoft)),
      textSelectionTheme: TextSelectionThemeData(cursorColor: p.brand, selectionColor: p.brand.withValues(alpha: 0.25), selectionHandleColor: p.brand),
      expansionTileTheme: ExpansionTileThemeData(
        iconColor: p.brand,
        collapsedIconColor: p.inkSoft,
        textColor: p.ink,
        collapsedTextColor: p.ink,
        shape: const Border(),
        collapsedShape: const Border(),
      ),
      dropdownMenuTheme: DropdownMenuThemeData(
        menuStyle: MenuStyle(backgroundColor: WidgetStatePropertyAll(p.surface), surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent)),
      ),
      menuTheme: MenuThemeData(
        style: MenuStyle(backgroundColor: WidgetStatePropertyAll(p.surface), surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent)),
      ),
      datePickerTheme: DatePickerThemeData(
        backgroundColor: p.surface,
        surfaceTintColor: Colors.transparent,
        headerBackgroundColor: p.brand,
        headerForegroundColor: Colors.white,
        todayForegroundColor: WidgetStatePropertyAll(p.brand),
        todayBorder: BorderSide(color: p.brand),
        dayForegroundColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? Colors.white : (s.contains(WidgetState.disabled) ? p.line : p.ink)),
        dayBackgroundColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? p.brand : null),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.lg)),
      ),
      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(color: p.ink, borderRadius: BorderRadius.circular(AppRadius.xs)),
        textStyle: font(color: onInk, fontSize: 12.5, fontWeight: FontWeight.w600),
      ),
      badgeTheme: BadgeThemeData(backgroundColor: p.brand, textColor: Colors.white),
      sliderTheme: SliderThemeData(activeTrackColor: p.brand, thumbColor: p.brand, inactiveTrackColor: p.surfaceAlt),
    );
  }
}

class _LucideBack {
  static const icon = LucideIcons.arrowLeft;
  static const close = LucideIcons.x;
}

/// Sistem çubukları (durum + gezinme) tema rengine uyar: AppBar'ı olmayan ekranlarda da doğru görünür
SystemUiOverlayStyle systemBarsFor(AppPalette p) => SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: p.dark ? Brightness.light : Brightness.dark,
      statusBarBrightness: p.dark ? Brightness.dark : Brightness.light,
      systemNavigationBarColor: p.surface,
      systemNavigationBarIconBrightness: p.dark ? Brightness.light : Brightness.dark,
      systemNavigationBarDividerColor: Colors.transparent,
    );
