import 'dart:io';
import 'dart:isolate';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_color_utilities/material_color_utilities.dart';

import '../audio/audio_providers.dart';
import '../settings/app_settings.dart';
import 'app_theme.dart';

/// Cover-art file of the current track, if any.
final currentArtPathProvider = Provider<String?>((ref) {
  final uri = ref.watch(
    currentMediaItemProvider.select((a) => a.value?.artUri),
  );
  if (uri == null || uri.scheme != 'file') return null;
  return uri.toFilePath();
});

/// Dominant colour extracted from the current track's cover art, or null when
/// "Dynamic album art colour" is off or the track has no art.
final dynamicSeedProvider = FutureProvider<Color?>((ref) async {
  final enabled = ref.watch(settingsProvider.select((s) => s.dynamicColor));
  if (!enabled) return null;
  final artPath = ref.watch(currentArtPathProvider);
  if (artPath == null || !File(artPath).existsSync()) return null;
  try {
    final seed = await coverSeedColor(artPath);
    if (seed == null) return null;
    // Same result as ColorScheme.fromImageProvider, which returned the
    // light scheme's primary.
    return ColorScheme.fromSeed(seedColor: seed).primary;
  } catch (_) {
    return null;
  }
});

/// The most suitable theme colour in a cover image.
///
/// The image is decoded small by the engine and the colour quantizing runs
/// in a background isolate, so changing songs never stalls the UI (unlike
/// ColorScheme.fromImageProvider, which does all of it on the UI thread).
Future<Color?> coverSeedColor(String path) async {
  final bytes = await File(path).readAsBytes();
  final codec = await ui.instantiateImageCodec(
    bytes,
    targetWidth: 64,
    targetHeight: 64,
  );
  final frame = await codec.getNextFrame();
  codec.dispose();
  final rgba = await frame.image.toByteData();
  frame.image.dispose();
  if (rgba == null) return null;
  final pixels = rgba.buffer.asUint8List();
  final argb = await Isolate.run(() => _scoreSeed(pixels));
  return argb == null ? null : Color(argb);
}

Future<int?> _scoreSeed(List<int> rgba) async {
  final pixels = <int>[];
  for (var i = 0; i + 3 < rgba.length; i += 4) {
    final a = rgba[i + 3];
    if (a < 255) continue; // Skip transparent edges.
    pixels.add((a << 24) | (rgba[i] << 16) | (rgba[i + 1] << 8) | rgba[i + 2]);
  }
  if (pixels.isEmpty) return null;
  final result = await QuantizerCelebi().quantize(pixels, 128);
  final scored = Score.score(result.colorToCount, desired: 1);
  return scored.isEmpty ? null : scored.first;
}

/// The seed colour in effect: album art colour when available, else accent.
final seedColorProvider = Provider<Color>((ref) {
  final accent = ref.watch(settingsProvider.select((s) => s.accent));
  final dynamicSeed = ref.watch(dynamicSeedProvider).value;
  return dynamicSeed ?? accent;
});

@immutable
class PlaySirThemes {
  const PlaySirThemes(this.light, this.dark, this.mode);

  final ThemeData light;
  final ThemeData dark;
  final ThemeMode mode;
}

final themesProvider = Provider<PlaySirThemes>((ref) {
  final seed = ref.watch(seedColorProvider);
  final mode = ref.watch(settingsProvider.select((s) => s.themeMode));
  final darkVariant = mode == AppThemeMode.amoled
      ? ThemeVariant.amoled
      : ThemeVariant.dark;
  return PlaySirThemes(
    PlaySirTheme.build(seed, ThemeVariant.light),
    PlaySirTheme.build(seed, darkVariant),
    switch (mode) {
      AppThemeMode.system => ThemeMode.system,
      AppThemeMode.light => ThemeMode.light,
      AppThemeMode.dark || AppThemeMode.amoled => ThemeMode.dark,
    },
  );
});
