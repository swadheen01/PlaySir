import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app_database.dart';
import 'models.dart';
import 'playlist_repository.dart';
import 'song_repository.dart';
import 'stats_recorder.dart';

/// Overridden in `main()` with the opened database.
final appDatabaseProvider = Provider<AppDatabase>(
  (ref) => throw StateError('appDatabaseProvider must be overridden'),
);

/// Overridden in `main()` with the recorder attached to the audio engine.
final statsRecorderProvider = Provider<DbStatsRecorder>(
  (ref) => throw StateError('statsRecorderProvider must be overridden'),
);

final songRepositoryProvider = Provider<SongRepository>(
  (ref) => SongRepository(ref.watch(appDatabaseProvider)),
);

final playlistRepositoryProvider = Provider<PlaylistRepository>(
  (ref) => PlaylistRepository(ref.watch(appDatabaseProvider)),
);

/// A counter bumped whenever a slice of the database changes. Query providers
/// watch the matching revision and re-run when it moves.
class Revision extends Notifier<int> {
  @override
  int build() => 0;

  void bump() => state++;
}

/// Songs table content changed (scan).
final libraryRevisionProvider = NotifierProvider<Revision, int>(Revision.new);

/// Play counts / listening time changed.
final statsRevisionProvider = NotifierProvider<Revision, int>(Revision.new);

/// Playlists or their songs changed.
final playlistsRevisionProvider = NotifierProvider<Revision, int>(Revision.new);

// -----------------------------------------------------------------------------
// Favorites
// -----------------------------------------------------------------------------

class FavoritesController extends AsyncNotifier<Set<int>> {
  @override
  Future<Set<int>> build() {
    ref.watch(libraryRevisionProvider);
    return ref.watch(songRepositoryProvider).favoriteIds();
  }

  bool isFavorite(int songId) => state.value?.contains(songId) ?? false;

  /// Optimistic toggle: the heart flips instantly, the write follows.
  Future<void> toggle(int songId) async {
    final current = state.value ?? const <int>{};
    final next = Set<int>.of(current);
    final makeFavorite = !next.contains(songId);
    makeFavorite ? next.add(songId) : next.remove(songId);
    state = AsyncData(next);
    try {
      await ref.read(songRepositoryProvider).setFavorite(songId, makeFavorite);
    } catch (_) {
      state = AsyncData(current);
      rethrow;
    }
  }
}

final favoriteIdsProvider =
    AsyncNotifierProvider<FavoritesController, Set<int>>(
      FavoritesController.new,
    );

// -----------------------------------------------------------------------------
// Smart lists & stats queries
// -----------------------------------------------------------------------------

final favoriteSongsProvider = FutureProvider.autoDispose<List<Song>>((ref) {
  ref.watch(favoriteIdsProvider);
  ref.watch(libraryRevisionProvider);
  return ref.watch(songRepositoryProvider).favorites();
});

final mostPlayedProvider = FutureProvider.autoDispose<List<Song>>((ref) {
  ref.watch(statsRevisionProvider);
  ref.watch(libraryRevisionProvider);
  return ref.watch(songRepositoryProvider).mostPlayed();
});

final recentlyAddedProvider = FutureProvider.autoDispose<List<Song>>((ref) {
  ref.watch(libraryRevisionProvider);
  return ref.watch(songRepositoryProvider).recentlyAdded();
});

final recentlyPlayedProvider = FutureProvider.autoDispose<List<Song>>((ref) {
  ref.watch(statsRevisionProvider);
  ref.watch(libraryRevisionProvider);
  return ref.watch(songRepositoryProvider).recentlyPlayed();
});

final listeningSummaryProvider = FutureProvider.autoDispose<ListeningSummary>((
  ref,
) {
  ref.watch(statsRevisionProvider);
  return ref.watch(songRepositoryProvider).summary();
});

final topArtistsProvider = FutureProvider.autoDispose<List<TopArtist>>((ref) {
  ref.watch(statsRevisionProvider);
  return ref.watch(songRepositoryProvider).topArtists();
});

final topTracksProvider = FutureProvider.autoDispose<List<Song>>((ref) {
  ref.watch(statsRevisionProvider);
  return ref.watch(songRepositoryProvider).mostPlayed(limit: 5);
});

// -----------------------------------------------------------------------------
// Playlists
// -----------------------------------------------------------------------------

final playlistsProvider = FutureProvider<List<Playlist>>((ref) {
  ref.watch(playlistsRevisionProvider);
  ref.watch(libraryRevisionProvider);
  return ref.watch(playlistRepositoryProvider).playlists();
});

final playlistSongsProvider = FutureProvider.autoDispose
    .family<List<Song>, int>((ref, playlistId) {
      ref.watch(playlistsRevisionProvider);
      ref.watch(libraryRevisionProvider);
      return ref.watch(playlistRepositoryProvider).songs(playlistId);
    });
