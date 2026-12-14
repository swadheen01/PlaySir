import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';

/// Visual tokens for the frosted-glass look, attached to [ThemeData] so every
/// glass widget adapts to Light, Dark and AMOLED automatically.
@immutable
class GlassTheme extends ThemeExtension<GlassTheme> {
  const GlassTheme({
    required this.background,
    required this.glows,
    required this.fill,
    required this.fillStrong,
    required this.border,
    required this.highlight,
    required this.shadow,
    required this.blurSigma,
  });

  /// Base colour painted under everything.
  final Color background;

  /// Soft coloured light blobs drawn over [background]; empty on AMOLED.
  final List<Color> glows;

  /// Panel fill (top-left of the gradient) and its stronger variant used for
  /// selected / primary elements.
  final Color fill;
  final Color fillStrong;

  /// Hairline border around panels.
  final Color border;

  /// Specular edge highlight at the top of panels.
  final Color highlight;

  final Color shadow;
  final double blurSigma;

  static GlassTheme of(BuildContext context) =>
      Theme.of(context).extension<GlassTheme>()!;

  @override
  GlassTheme copyWith({
    Color? background,
    List<Color>? glows,
    Color? fill,
    Color? fillStrong,
    Color? border,
    Color? highlight,
    Color? shadow,
    double? blurSigma,
  }) => GlassTheme(
    background: background ?? this.background,
    glows: glows ?? this.glows,
    fill: fill ?? this.fill,
    fillStrong: fillStrong ?? this.fillStrong,
    border: border ?? this.border,
    highlight: highlight ?? this.highlight,
    shadow: shadow ?? this.shadow,
    blurSigma: blurSigma ?? this.blurSigma,
  );

  @override
  GlassTheme lerp(GlassTheme? other, double t) {
    if (other == null) return this;
    final glowCount = glows.length > other.glows.length
        ? glows.length
        : other.glows.length;
    return GlassTheme(
      background: Color.lerp(background, other.background, t)!,
      glows: [
        for (var i = 0; i < glowCount; i++)
          Color.lerp(
            i < glows.length ? glows[i] : Colors.transparent,
            i < other.glows.length ? other.glows[i] : Colors.transparent,
            t,
          )!,
      ],
      fill: Color.lerp(fill, other.fill, t)!,
      fillStrong: Color.lerp(fillStrong, other.fillStrong, t)!,
      border: Color.lerp(border, other.border, t)!,
      highlight: Color.lerp(highlight, other.highlight, t)!,
      shadow: Color.lerp(shadow, other.shadow, t)!,
      blurSigma: lerpDouble(blurSigma, other.blurSigma, t)!,
    );
  }
}
