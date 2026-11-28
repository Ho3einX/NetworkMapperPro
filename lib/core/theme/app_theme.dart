import 'package:material_ui/material_ui.dart';

/// Brand palette: deep navy / charcoal surfaces, blue + cyan accents and
/// semantic colours (green = success, orange = warning, red = error/blocked).
class AppColors {
  AppColors._();
  static const blue = Color(0xFF3B82F6);
  static const cyan = Color(0xFF22D3EE);
  static const success = Color(0xFF22C55E);
  static const warning = Color(0xFFF59E0B);
  static const danger = Color(0xFFEF4444);
  static const purple = Color(0xFFA78BFA);
  static const muted = Color(0xFF94A3B8);

  static const darkBackground = Color(0xFF070D1A);
  static const darkSurface = Color(0xFF0F172A);
  static const darkSurfaceHigh = Color(0xFF16213A);
  static const lightBackground = Color(0xFFF3F6FB);

  static const headerGradient = LinearGradient(
    begin: Alignment.topRight,
    end: Alignment.bottomLeft,
    colors: [Color(0xFF0E2A47), Color(0xFF0A1428)],
  );

  /// HTTP method colours used across the Web Tester.
  static Color method(String m) => switch (m.toUpperCase()) {
    'GET' => blue,
    'POST' => success,
    'PUT' => warning,
    'PATCH' => const Color(0xFFFB923C),
    'DELETE' => danger,
    'HEAD' => cyan,
    'OPTIONS' => purple,
    _ => muted,
  };

  static Color status(int? code) {
    if (code == null || code == 0) return muted;
    if (code < 300) return success;
    if (code < 400) return cyan;
    if (code < 500) return warning;
    return danger;
  }
}

class AppTheme {
  AppTheme._();
  static const fontFamily = 'Vazirmatn';

  /// Monospace style for technical data (URLs, IPs, headers, JSON).
  static const mono = TextStyle(fontFamily: 'monospace', fontFamilyFallback: [fontFamily], fontSize: 12.5, height: 1.4);

  static ThemeData dark() => _build(Brightness.dark);
  static ThemeData light() => _build(Brightness.light);

  static ThemeData _build(Brightness b) {
    final dark = b == Brightness.dark;
    var scheme = ColorScheme.fromSeed(seedColor: AppColors.blue, brightness: b, secondary: AppColors.cyan);
    if (dark) {
      scheme = scheme.copyWith(
        surface: AppColors.darkSurface,
        surfaceContainerHighest: AppColors.darkSurfaceHigh,
        surfaceContainer: const Color(0xFF111B31),
        primary: const Color(0xFF60A5FA),
        error: AppColors.danger,
      );
    }
    final base = ThemeData(useMaterial3: true, colorScheme: scheme, fontFamily: fontFamily, brightness: b);
    final border = dark ? Colors.white.withValues(alpha: 0.07) : Colors.black.withValues(alpha: 0.08);
    return base.copyWith(
      scaffoldBackgroundColor: dark ? AppColors.darkBackground : AppColors.lightBackground,
      appBarTheme: AppBarTheme(
        backgroundColor: dark ? AppColors.darkBackground : AppColors.lightBackground,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        centerTitle: false,
        titleTextStyle: TextStyle(
          fontFamily: fontFamily,
          fontSize: 19,
          fontWeight: FontWeight.w700,
          color: scheme.onSurface,
        ),
      ),
      cardTheme: CardThemeData(
        color: dark ? AppColors.darkSurface : Colors.white,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: border),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: dark ? AppColors.darkSurface : Colors.white,
        indicatorColor: scheme.primary.withValues(alpha: 0.18),
        labelTextStyle: WidgetStateProperty.all(const TextStyle(fontFamily: fontFamily, fontSize: 11)),
      ),
      navigationRailTheme: NavigationRailThemeData(
        backgroundColor: dark ? AppColors.darkSurface : Colors.white,
        indicatorColor: scheme.primary.withValues(alpha: 0.18),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: dark ? AppColors.darkSurfaceHigh : const Color(0xFFE9EEF6),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        isDense: true,
      ),
      dividerTheme: DividerThemeData(color: border, space: 1),
      snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating),
      chipTheme: base.chipTheme.copyWith(shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10))),
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {TargetPlatform.android: FadeForwardsPageTransitionsBuilder()},
      ),
    );
  }
}

/// Consistent spacing scale.
class Gap {
  Gap._();
  static const xs = 4.0, sm = 8.0, md = 16.0, lg = 24.0, xl = 32.0;
}
