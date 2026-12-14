import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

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
    final scheme = await ColorScheme.fromImageProvider(
      provider: ResizeImage(FileImage(File(artPath)), width: 96, height: 96),
    );
    return scheme.primary;
  } catch (_) {
    return null;
  }
});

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
