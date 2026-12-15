import 'package:flutter/cupertino.dart' show CupertinoPageTransitionsBuilder;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'glass_theme.dart';

enum ThemeVariant { light, dark, amoled }

/// Builds PlaySir's Material 3 themes around a seed colour.
abstract final class PlaySirTheme {
  static ThemeData build(Color seed, ThemeVariant variant) {
    final brightness = variant == ThemeVariant.light
        ? Brightness.light
        : Brightness.dark;
    var scheme = ColorScheme.fromSeed(
      seedColor: seed,
      brightness: brightness,
      dynamicSchemeVariant: DynamicSchemeVariant.vibrant,
    );

    final glass = switch (variant) {
      ThemeVariant.light => GlassTheme(
        background: Color.lerp(const Color(0xFFEFF3F9), scheme.primary, 0.06)!,
        glows: [
          scheme.primary.withValues(alpha: 0.35),
          scheme.tertiary.withValues(alpha: 0.25),
          scheme.secondary.withValues(alpha: 0.22),
        ],
        fill: Colors.white.withValues(alpha: 0.55),
        fillStrong: Colors.white.withValues(alpha: 0.85),
        border: Colors.white.withValues(alpha: 0.75),
        highlight: Colors.white.withValues(alpha: 0.9),
        shadow: scheme.primary.withValues(alpha: 0.10),
        blurSigma: 22,
      ),
      ThemeVariant.dark => GlassTheme(
        background: Color.lerp(const Color(0xFF060A12), scheme.primary, 0.10)!,
        glows: [
          scheme.primary.withValues(alpha: 0.55),
          scheme.tertiary.withValues(alpha: 0.35),
          scheme.secondary.withValues(alpha: 0.30),
        ],
        fill: Colors.white.withValues(alpha: 0.09),
        fillStrong: Colors.white.withValues(alpha: 0.18),
        border: Colors.white.withValues(alpha: 0.16),
        highlight: Colors.white.withValues(alpha: 0.28),
        shadow: Colors.black.withValues(alpha: 0.30),
        blurSigma: 24,
      ),
      ThemeVariant.amoled => GlassTheme(
        background: Colors.black,
        glows: const [],
        fill: Colors.white.withValues(alpha: 0.06),
        fillStrong: Colors.white.withValues(alpha: 0.14),
        border: Colors.white.withValues(alpha: 0.12),
        highlight: Colors.white.withValues(alpha: 0.20),
        shadow: Colors.transparent,
        blurSigma: 20,
      ),
    };

    if (variant == ThemeVariant.amoled) {
      scheme = scheme.copyWith(
        surface: Colors.black,
        surfaceContainerLowest: Colors.black,
        surfaceContainerLow: const Color(0xFF080808),
        surfaceContainer: const Color(0xFF0E0E0E),
        surfaceContainerHigh: const Color(0xFF141414),
        surfaceContainerHighest: const Color(0xFF1A1A1A),
      );
    }

    final base = ThemeData(
      colorScheme: scheme,
      useMaterial3: true,
      brightness: brightness,
    );
    final onSurface = scheme.onSurface;

    return base.copyWith(
      scaffoldBackgroundColor: Colors.transparent,
      canvasColor: glass.background,
      extensions: [glass],
      splashFactory: InkSparkle.splashFactory,
      textTheme: base.textTheme.copyWith(
        displaySmall: base.textTheme.displaySmall?.copyWith(
          fontWeight: FontWeight.w700,
          letterSpacing: -0.5,
        ),
        headlineMedium: base.textTheme.headlineMedium?.copyWith(
          fontWeight: FontWeight.w700,
          letterSpacing: -0.5,
        ),
        titleLarge: base.textTheme.titleLarge?.copyWith(
          fontWeight: FontWeight.w700,
        ),
        titleMedium: base.textTheme.titleMedium?.copyWith(
          fontWeight: FontWeight.w600,
        ),
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        systemOverlayStyle: _overlayStyle(brightness),
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        modalBackgroundColor: Colors.transparent,
        modalElevation: 0,
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: Color.alphaBlend(
          glass.fillStrong,
          glass.background.withValues(alpha: 0.96),
        ),
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(28),
          side: BorderSide(color: glass.border),
        ),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: Color.alphaBlend(glass.fillStrong, glass.background),
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: glass.border),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: Color.alphaBlend(glass.fillStrong, glass.background),
        contentTextStyle: base.textTheme.bodyMedium?.copyWith(color: onSurface),
        actionTextColor: scheme.primary,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: glass.border),
        ),
        elevation: 0,
      ),
      sliderTheme: SliderThemeData(
        trackHeight: 4,
        activeTrackColor: onSurface,
        inactiveTrackColor: onSurface.withValues(alpha: 0.18),
        thumbColor: onSurface,
        overlayColor: onSurface.withValues(alpha: 0.12),
        thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
        overlayShape: const RoundSliderOverlayShape(overlayRadius: 16),
        trackShape: const RoundedRectSliderTrackShape(),
      ),
      switchTheme: SwitchThemeData(
        trackOutlineColor: WidgetStatePropertyAll(glass.border),
      ),
      listTileTheme: ListTileThemeData(
        iconColor: onSurface.withValues(alpha: 0.8),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: glass.fill,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(18),
          borderSide: BorderSide(color: glass.border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(18),
          borderSide: BorderSide(color: glass.border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(18),
          borderSide: BorderSide(color: scheme.primary, width: 1.4),
        ),
      ),
      tabBarTheme: TabBarThemeData(
        dividerHeight: 0,
        indicatorSize: TabBarIndicatorSize.tab,
        labelColor: onSurface,
        unselectedLabelColor: onSurface.withValues(alpha: 0.6),
        labelStyle: base.textTheme.labelLarge?.copyWith(
          fontWeight: FontWeight.w700,
        ),
        unselectedLabelStyle: base.textTheme.labelLarge,
        indicator: BoxDecoration(
          color: glass.fillStrong,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: glass.border),
        ),
        overlayColor: const WidgetStatePropertyAll(Colors.transparent),
        splashFactory: NoSplash.splashFactory,
      ),
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          // Zoom snapshots the pages while animating, so frosted-glass pages
          // aren't re-blurred on every frame of the transition.
          TargetPlatform.android: ZoomPageTransitionsBuilder(),
          TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
        },
      ),
    );
  }

  static SystemUiOverlayStyle _overlayStyle(Brightness brightness) =>
      (brightness == Brightness.dark
              ? SystemUiOverlayStyle.light
              : SystemUiOverlayStyle.dark)
          .copyWith(
            statusBarColor: Colors.transparent,
            systemNavigationBarColor: Colors.transparent,
            systemNavigationBarContrastEnforced: false,
          );
}
