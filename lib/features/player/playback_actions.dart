import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/audio/audio_providers.dart';
import '../../core/audio/playsir_audio_handler.dart';
import '../../core/database/models.dart';

/// UI-facing playback commands that take [Song]s.
class PlaybackActions {
  PlaybackActions(this._handler);

  final PlaySirAudioHandler _handler;

  /// Replaces the queue with [songs] and plays from [index].
  Future<void> playSongs(List<Song> songs, {int index = 0}) {
    if (songs.isEmpty) return Future.value();
    return _handler.loadQueue(
      songs.map((s) => s.toMediaItem()).toList(),
      initialIndex: index,
    );
  }

  /// Replaces the queue with [songs], shuffled, starting at a random song.
  Future<void> shuffleSongs(List<Song> songs) {
    if (songs.isEmpty) return Future.value();
    return _handler.loadQueue(
      songs.map((s) => s.toMediaItem()).toList(),
      initialIndex: Random().nextInt(songs.length),
      shuffle: true,
    );
  }

  Future<void> playNext(List<Song> songs) =>
      _handler.playNext(songs.map((s) => s.toMediaItem()).toList());

  Future<void> addToQueue(List<Song> songs) =>
      _handler.addToQueue(songs.map((s) => s.toMediaItem()).toList());
}

final playbackActionsProvider = Provider<PlaybackActions>(
  (ref) => PlaybackActions(ref.watch(audioHandlerProvider)),
);
