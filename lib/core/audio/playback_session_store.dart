import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../database/models.dart';
import '../database/song_repository.dart';
import 'playsir_audio_handler.dart';

/// Remembers the queue, current track, position, shuffle and repeat across
/// app restarts, and restores them (paused) on launch.
class PlaybackSessionStore {
  PlaybackSessionStore({required this.prefs, required this.handler});

  final SharedPreferences prefs;
  final PlaySirAudioHandler handler;

  static const _kQueue = 'session.queue';
  static const _kIndex = 'session.index';
  static const _kPosition = 'session.positionMs';
  static const _kShuffle = 'session.shuffle';
  static const _kRepeat = 'session.repeat';

  final List<StreamSubscription<dynamic>> _subscriptions = [];
  Timer? _timer;
  List<MediaItem>? _savedQueue;

  /// Loads the previous session into the player without starting playback.
  Future<void> restore(SongRepository songs) async {
    final paths = prefs.getStringList(_kQueue);
    if (paths == null || paths.isEmpty) return;
    final savedIndex = prefs.getInt(_kIndex) ?? 0;
    final byPath = {for (final s in await songs.songsByPaths(paths)) s.path: s};

    final items = <MediaItem>[];
    var index = 0;
    var currentFound = false;
    for (var i = 0; i < paths.length; i++) {
      final Song? song = byPath[paths[i]];
      if (song == null) continue; // File deleted since last run.
      if (i == savedIndex) {
        index = items.length;
        currentFound = true;
      }
      items.add(song.toMediaItem());
    }
    if (items.isEmpty) return;

    await handler.loadQueue(
      items,
      initialIndex: index,
      initialPosition: currentFound
          ? Duration(milliseconds: prefs.getInt(_kPosition) ?? 0)
          : Duration.zero,
      autoPlay: false,
      shuffle: false,
    );
    if (prefs.getBool(_kShuffle) ?? false) {
      await handler.enableShuffleKeepingOrder();
    }
    final repeat = AudioServiceRepeatMode.values
        .where((m) => m.name == prefs.getString(_kRepeat))
        .firstOrNull;
    if (repeat != null) await handler.setRepeatMode(repeat);
  }

  /// Starts saving on track change, pause, mode change and every 15 s of play.
  void attach() {
    _subscriptions
      ..add(
        handler.mediaItem.map((m) => m?.id).distinct().listen((_) => save()),
      )
      ..add(
        handler.playbackState
            .map((s) => (s.playing, s.shuffleMode, s.repeatMode))
            .distinct()
            .listen((_) => save()),
      );
    _timer = Timer.periodic(const Duration(seconds: 15), (_) {
      if (handler.playbackState.value.playing) save();
    });
  }

  Future<void> save() async {
    final queue = handler.queue.value;
    if (queue.isEmpty) return;
    final state = handler.playbackState.value;
    if (!identical(queue, _savedQueue)) {
      _savedQueue = queue;
      // The queue is stored in play order, so a shuffled queue comes back in
      // the same order (see enableShuffleKeepingOrder).
      await prefs.setStringList(_kQueue, queue.map((m) => m.id).toList());
    }
    await prefs.setInt(_kIndex, state.queueIndex ?? 0);
    await prefs.setInt(_kPosition, state.position.inMilliseconds);
    await prefs.setBool(
      _kShuffle,
      state.shuffleMode != AudioServiceShuffleMode.none,
    );
    await prefs.setString(_kRepeat, state.repeatMode.name);
  }

  Future<void> dispose() async {
    _timer?.cancel();
    for (final s in _subscriptions) {
      await s.cancel();
    }
  }
}
