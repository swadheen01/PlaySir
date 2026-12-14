import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../core/audio/audio_providers.dart';
import '../../core/database/database_providers.dart';
import '../../core/database/models.dart';
import '../../core/settings/app_settings.dart';
import 'library_scanner.dart';

final libraryScannerProvider = Provider<LibraryScanner>(
  (ref) => LibraryScanner(ref.watch(songRepositoryProvider)),
);

@immutable
class ScanState {
  const ScanState({
    this.access = LibraryAccess.unknown,
    this.scanning = false,
    this.done = 0,
    this.total = 0,
    this.lastSummary,
    this.error,
  });

  final LibraryAccess access;
  final bool scanning;
  final int done;
  final int total;
  final ScanSummary? lastSummary;
  final String? error;

  double? get progress => total == 0 ? null : done / total;

  ScanState copyWith({
    LibraryAccess? access,
    bool? scanning,
    int? done,
    int? total,
    ScanSummary? lastSummary,
    String? error,
    bool clearError = false,
  }) => ScanState(
    access: access ?? this.access,
    scanning: scanning ?? this.scanning,
    done: done ?? this.done,
    total: total ?? this.total,
    lastSummary: lastSummary ?? this.lastSummary,
    error: clearError ? null : (error ?? this.error),
  );
}

class ScanController extends Notifier<ScanState> {
  @override
  ScanState build() => const ScanState();

  LibraryScanner get _scanner => ref.read(libraryScannerProvider);

  /// Startup: check permission silently, then refresh the library in the
  /// background (cached songs are shown immediately meanwhile).
  Future<void> initialize() async {
    var access = await _scanner.checkAccess();
    // First launch: ask right away instead of making the user find a button.
    final prefs = ref.read(sharedPreferencesProvider);
    const askedKey = 'library.permissionAsked';
    if (access == LibraryAccess.denied && !(prefs.getBool(askedKey) ?? false)) {
      await prefs.setBool(askedKey, true);
      access = await _scanner.requestAccess();
    }
    state = state.copyWith(access: access);
    if (access == LibraryAccess.granted) await rescan();
  }

  /// "Allow access" button: asks for permission (or opens system settings if
  /// it was permanently denied) and scans when granted.
  Future<void> requestAccessAndScan() async {
    if (state.access == LibraryAccess.permanentlyDenied) {
      await openAppSettings();
      final access = await _scanner.checkAccess();
      state = state.copyWith(access: access);
      if (access == LibraryAccess.granted) await rescan();
      return;
    }
    final access = await _scanner.requestAccess();
    state = state.copyWith(access: access);
    if (access == LibraryAccess.granted) await rescan();
  }

  Future<ScanSummary?> rescan() async {
    if (state.scanning) return null;
    state = state.copyWith(scanning: true, done: 0, total: 0, clearError: true);
    try {
      final summary = await _scanner.scan(
        onProgress: (done, total) {
          state = state.copyWith(done: done, total: total);
        },
      );
      state = state.copyWith(scanning: false, lastSummary: summary);
      ref.read(libraryRevisionProvider.notifier).bump();
      return summary;
    } catch (e) {
      state = state.copyWith(scanning: false, error: e.toString());
      return null;
    }
  }
}

final scanControllerProvider = NotifierProvider<ScanController, ScanState>(
  ScanController.new,
);

// -----------------------------------------------------------------------------
// Songs
// -----------------------------------------------------------------------------

/// Every song in the database (unfiltered).
final allSongsProvider = FutureProvider<List<Song>>((ref) {
  ref.watch(libraryRevisionProvider);
  return ref.watch(songRepositoryProvider).allSongs();
});

/// Songs visible in the library: short clips (when enabled) and songs in
/// hidden folders are filtered out.
final librarySongsProvider = Provider<AsyncValue<List<Song>>>((ref) {
  final hideShort = ref.watch(settingsProvider.select((s) => s.hideShortClips));
  final settings = ref.watch(settingsProvider.select((s) => s.hiddenFolders));
  final hidden = AppSettings(hiddenFolders: settings);
  return ref.watch(allSongsProvider).whenData((songs) {
    if (!hideShort && settings.isEmpty) return songs;
    final min = AppSettings.shortClipThreshold.inMilliseconds;
    return songs
        .where((s) {
          // Unknown durations (0) stay visible.
          if (hideShort && s.durationMs != 0 && s.durationMs < min) {
            return false;
          }
          return settings.isEmpty || !hidden.isFolderHidden(s.folder);
        })
        .toList(growable: false);
  });
});

/// Every folder that contains music, hidden or not (for the folder manager).
final allFolderPathsProvider = Provider<List<String>>((ref) {
  final songs = ref.watch(allSongsProvider).value ?? const <Song>[];
  return songs.map((s) => s.folder).toSet().toList()
    ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
});

/// Library songs in the user's chosen order.
final sortedSongsProvider = Provider<AsyncValue<List<Song>>>((ref) {
  final sort = ref.watch(settingsProvider.select((s) => s.songSort));
  return ref.watch(librarySongsProvider).whenData((songs) {
    final list = List<Song>.of(songs);
    int byTitle(Song a, Song b) =>
        a.title.toLowerCase().compareTo(b.title.toLowerCase());
    switch (sort) {
      case SongSort.title:
        break; // Already ordered by title in SQL.
      case SongSort.artist:
        list.sort((a, b) {
          final c = a.displayArtist.toLowerCase().compareTo(
            b.displayArtist.toLowerCase(),
          );
          return c != 0 ? c : byTitle(a, b);
        });
      case SongSort.album:
        list.sort((a, b) {
          final c = a.displayAlbum.toLowerCase().compareTo(
            b.displayAlbum.toLowerCase(),
          );
          return c != 0
              ? c
              : (a.trackNumber ?? 0).compareTo(b.trackNumber ?? 0);
        });
      case SongSort.dateAdded:
        list.sort((a, b) => b.dateAdded.compareTo(a.dateAdded));
      case SongSort.duration:
        list.sort((a, b) => b.durationMs.compareTo(a.durationMs));
    }
    return list;
  });
});

final songsByIdProvider = Provider<Map<int, Song>>((ref) {
  final songs = ref.watch(allSongsProvider).value ?? const <Song>[];
  return {for (final s in songs) s.id: s};
});

/// Database id of the song that is playing now.
final currentSongIdProvider = Provider<int?>((ref) {
  return ref.watch(
    currentMediaItemProvider.select((a) {
      final extras = a.value?.extras;
      return extras == null ? null : extras['songId'] as int?;
    }),
  );
});

final currentSongProvider = Provider<Song?>((ref) {
  final id = ref.watch(currentSongIdProvider);
  if (id == null) return null;
  return ref.watch(songsByIdProvider)[id];
});

// -----------------------------------------------------------------------------
// Albums / Artists / Folders
// -----------------------------------------------------------------------------

int _trackOrder(Song a, Song b) {
  final disc = (a.discNumber ?? 0).compareTo(b.discNumber ?? 0);
  if (disc != 0) return disc;
  final track = (a.trackNumber ?? 9999).compareTo(b.trackNumber ?? 9999);
  return track != 0 ? track : a.title.compareTo(b.title);
}

/// Grouping key of the album a song belongs to.
String albumKeyOf(Song s) =>
    '${s.displayAlbum.toLowerCase()}|${s.displayAlbumArtist.toLowerCase()}';

final albumsProvider = Provider<List<Album>>((ref) {
  final songs = ref.watch(librarySongsProvider).value ?? const <Song>[];
  final groups = <String, List<Song>>{};
  for (final s in songs) {
    (groups[albumKeyOf(s)] ??= []).add(s);
  }
  final albums =
      groups.entries.map((e) {
        final list = e.value..sort(_trackOrder);
        final first = list.first;
        return Album(
          key: e.key,
          title: first.displayAlbum,
          artist: first.displayAlbumArtist,
          songs: List.unmodifiable(list),
          artPath: list
              .firstWhere((s) => s.artPath != null, orElse: () => first)
              .artPath,
          year: list
              .map((s) => s.year)
              .whereType<int>()
              .fold<int?>(null, (max, y) => max == null || y > max ? y : max),
        );
      }).toList()..sort(
        (a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()),
      );
  return albums;
});

final artistsProvider = Provider<List<Artist>>((ref) {
  final songs = ref.watch(librarySongsProvider).value ?? const <Song>[];
  final groups = <String, List<Song>>{};
  for (final s in songs) {
    (groups[s.displayArtist] ??= []).add(s);
  }
  final artists =
      groups.entries.map((e) {
          final list = e.value
            ..sort((a, b) {
              final c = a.displayAlbum.compareTo(b.displayAlbum);
              return c != 0 ? c : _trackOrder(a, b);
            });
          return Artist(
            name: e.key,
            songs: List.unmodifiable(list),
            albumCount: list.map((s) => s.displayAlbum).toSet().length,
            artPath: list
                .firstWhere((s) => s.artPath != null, orElse: () => list.first)
                .artPath,
          );
        }).toList()
        ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  return artists;
});

final foldersProvider = Provider<List<MusicFolder>>((ref) {
  final songs = ref.watch(librarySongsProvider).value ?? const <Song>[];
  final groups = <String, List<Song>>{};
  for (final s in songs) {
    (groups[s.folder] ??= []).add(s);
  }
  final folders =
      groups.entries
          .map(
            (e) => MusicFolder(
              path: e.key,
              songs: List.unmodifiable(
                e.value..sort(
                  (a, b) =>
                      a.path.toLowerCase().compareTo(b.path.toLowerCase()),
                ),
              ),
            ),
          )
          .toList()
        ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  return folders;
});
