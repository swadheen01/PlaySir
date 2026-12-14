import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Overridden in `main()` with the loaded instance.
final sharedPreferencesProvider = Provider<SharedPreferences>(
  (ref) => throw StateError('sharedPreferencesProvider must be overridden'),
);

enum AppThemeMode {
  system('System'),
  light('Light'),
  dark('Dark'),
  amoled('AMOLED');

  const AppThemeMode(this.label);
  final String label;
}

enum SongSort {
  title('Title'),
  artist('Artist'),
  album('Album'),
  dateAdded('Recently added'),
  duration('Duration');

  const SongSort(this.label);
  final String label;
}

enum ArtStyle {
  disc('Spinning disc'),
  square('Rounded square');

  const ArtStyle(this.label);
  final String label;
}

/// Accent swatches offered in settings.
const List<Color> accentPalette = [
  Color(0xFF2F7BFF), // Ocean blue
  Color(0xFF00B4D8), // Glacier cyan
  Color(0xFF7C4DFF), // Violet
  Color(0xFFE040FB), // Orchid
  Color(0xFFFF4F79), // Rose
  Color(0xFFFF8A3D), // Amber
  Color(0xFF2EC27E), // Mint
  Color(0xFF9AA5B1), // Frost grey
];

@immutable
class AppSettings {
  const AppSettings({
    this.themeMode = AppThemeMode.dark,
    this.accent = const Color(0xFF2F7BFF),
    this.dynamicColor = true,
    this.hideShortClips = true,
    this.songSort = SongSort.title,
    this.artStyle = ArtStyle.disc,
    this.hiddenFolders = const {},
    this.visualizer = true,
  });

  final AppThemeMode themeMode;
  final Color accent;
  final bool dynamicColor;
  final bool hideShortClips;
  final SongSort songSort;
  final ArtStyle artStyle;

  /// Folders left out of the library (with everything inside them).
  final Set<String> hiddenFolders;

  /// Show the audio visualizer on Now Playing.
  final bool visualizer;

  /// True when [folder] is a hidden folder or inside one.
  bool isFolderHidden(String folder) => hiddenFolders.any(
    (hidden) => folder == hidden || folder.startsWith('$hidden/'),
  );

  /// Clips shorter than this are hidden when [hideShortClips] is on.
  static const Duration shortClipThreshold = Duration(seconds: 15);

  AppSettings copyWith({
    AppThemeMode? themeMode,
    Color? accent,
    bool? dynamicColor,
    bool? hideShortClips,
    SongSort? songSort,
    ArtStyle? artStyle,
    Set<String>? hiddenFolders,
    bool? visualizer,
  }) => AppSettings(
    themeMode: themeMode ?? this.themeMode,
    accent: accent ?? this.accent,
    dynamicColor: dynamicColor ?? this.dynamicColor,
    hideShortClips: hideShortClips ?? this.hideShortClips,
    songSort: songSort ?? this.songSort,
    artStyle: artStyle ?? this.artStyle,
    hiddenFolders: hiddenFolders ?? this.hiddenFolders,
    visualizer: visualizer ?? this.visualizer,
  );
}

class SettingsController extends Notifier<AppSettings> {
  static const _kTheme = 'settings.themeMode';
  static const _kAccent = 'settings.accent';
  static const _kDynamic = 'settings.dynamicColor';
  static const _kHideShort = 'settings.hideShortClips';
  static const _kSort = 'settings.songSort';
  static const _kArtStyle = 'settings.artStyle';
  static const _kHiddenFolders = 'settings.hiddenFolders';
  static const _kVisualizer = 'settings.visualizer';

  SharedPreferences get _prefs => ref.read(sharedPreferencesProvider);

  @override
  AppSettings build() {
    final prefs = ref.watch(sharedPreferencesProvider);
    const defaults = AppSettings();
    T byName<T extends Enum>(List<T> values, String key, T fallback) {
      final name = prefs.getString(key);
      return values.firstWhere((v) => v.name == name, orElse: () => fallback);
    }

    return AppSettings(
      themeMode: byName(AppThemeMode.values, _kTheme, defaults.themeMode),
      accent: Color(prefs.getInt(_kAccent) ?? defaults.accent.toARGB32()),
      dynamicColor: prefs.getBool(_kDynamic) ?? defaults.dynamicColor,
      hideShortClips: prefs.getBool(_kHideShort) ?? defaults.hideShortClips,
      songSort: byName(SongSort.values, _kSort, defaults.songSort),
      artStyle: byName(ArtStyle.values, _kArtStyle, defaults.artStyle),
      hiddenFolders: (prefs.getStringList(_kHiddenFolders) ?? const []).toSet(),
      visualizer: prefs.getBool(_kVisualizer) ?? defaults.visualizer,
    );
  }

  void setThemeMode(AppThemeMode mode) {
    _prefs.setString(_kTheme, mode.name);
    state = state.copyWith(themeMode: mode);
  }

  void setAccent(Color color) {
    _prefs.setInt(_kAccent, color.toARGB32());
    state = state.copyWith(accent: color);
  }

  void setDynamicColor(bool enabled) {
    _prefs.setBool(_kDynamic, enabled);
    state = state.copyWith(dynamicColor: enabled);
  }

  void setHideShortClips(bool hide) {
    _prefs.setBool(_kHideShort, hide);
    state = state.copyWith(hideShortClips: hide);
  }

  void setSongSort(SongSort sort) {
    _prefs.setString(_kSort, sort.name);
    state = state.copyWith(songSort: sort);
  }

  void setArtStyle(ArtStyle style) {
    _prefs.setString(_kArtStyle, style.name);
    state = state.copyWith(artStyle: style);
  }

  void hideFolder(String folder) =>
      _setHiddenFolders({...state.hiddenFolders, folder});

  void showFolder(String folder) =>
      _setHiddenFolders({...state.hiddenFolders}..remove(folder));

  void _setHiddenFolders(Set<String> folders) {
    _prefs.setStringList(_kHiddenFolders, folders.toList()..sort());
    state = state.copyWith(hiddenFolders: folders);
  }

  void setVisualizer(bool enabled) {
    _prefs.setBool(_kVisualizer, enabled);
    state = state.copyWith(visualizer: enabled);
  }
}

final settingsProvider = NotifierProvider<SettingsController, AppSettings>(
  SettingsController.new,
);
