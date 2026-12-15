import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';
import 'package:rxdart/rxdart.dart';

import 'listening_tracker.dart';
import 'media_item_x.dart';
import 'queue_shuffle_order.dart';
import 'sleep_timer.dart';

/// Position, buffered position and duration of the current track, combined so
/// the seek bar rebuilds from a single stream.
@immutable
class PositionData {
  const PositionData(this.position, this.bufferedPosition, this.duration);

  static const PositionData zero = PositionData(
    Duration.zero,
    Duration.zero,
    Duration.zero,
  );

  final Duration position;
  final Duration bufferedPosition;
  final Duration duration;
}

/// A-B repeat: loop the part of the track between [a] and [b].
@immutable
class ABRepeat {
  const ABRepeat({this.a, this.b});

  static const ABRepeat off = ABRepeat();

  final Duration? a;
  final Duration? b;

  /// Both points set: the section is looping.
  bool get isLooping => a != null && b != null;

  /// Only A set: waiting for the end point.
  bool get isWaitingForB => a != null && b == null;
}

/// The single audio engine of PlaySir.
///
/// Wraps one just_audio [AudioPlayer] and exposes it through audio_service so
/// the OS (notification, lock screen, Control Center, Bluetooth / wired media
/// buttons, Android Auto) and the Flutter UI drive the same state.
///
/// Queue indices in this class's public API are always **play-order
/// positions** - the order the user sees and hears, which differs from the
/// loading order while shuffle is on.
class PlaySirAudioHandler extends BaseAudioHandler
    with QueueHandler, SeekHandler {
  PlaySirAudioHandler() {
    _player = AudioPlayer(
      audioPipeline: AudioPipeline(
        androidAudioEffects: [
          if (_isAndroid) _equalizer = AndroidEqualizer(),
          if (_isAndroid) _loudnessEnhancer = AndroidLoudnessEnhancer(),
        ],
      ),
      // Skip unreadable/corrupt files instead of stopping the whole queue.
      maxSkipsOnError: 3,
    );
    sleepTimer = SleepTimer(player: _player, onExpire: _onSleepTimerExpired);
    listeningTracker = ListeningTracker(_player);
    _bindPlayerToService();
  }

  static final bool _isAndroid = !kIsWeb && Platform.isAndroid;

  late final AudioPlayer _player;
  late final SleepTimer sleepTimer;
  late final ListeningTracker listeningTracker;
  AndroidEqualizer? _equalizer;
  AndroidLoudnessEnhancer? _loudnessEnhancer;
  QueueShuffleOrder _shuffleOrder = QueueShuffleOrder();
  final List<StreamSubscription<dynamic>> _subscriptions = [];

  /// Android-only 5-band (device dependent) equalizer; null on iOS.
  AndroidEqualizer? get equalizer => _equalizer;

  /// Android-only loudness boost; null on iOS.
  AndroidLoudnessEnhancer? get loudnessEnhancer => _loudnessEnhancer;

  // ---------------------------------------------------------------------------
  // Streams for the UI layer.
  // ---------------------------------------------------------------------------

  Stream<PositionData> get positionDataStream =>
      Rx.combineLatest3<Duration, Duration, Duration?, PositionData>(
        _player.positionStream,
        _player.bufferedPositionStream,
        _player.durationStream,
        (position, buffered, duration) =>
            PositionData(position, buffered, duration ?? Duration.zero),
      );

  Stream<double> get speedStream => _player.speedStream;
  double get speed => _player.speed;

  /// Pitch shift in semitones (Android only; 0 = original key).
  Stream<double> get pitchSemitonesStream =>
      _player.pitchStream.map((p) => 12 * log(p) / ln2);

  /// Changes the key without changing the speed (-6..+6 semitones).
  Future<void> setPitchSemitones(double semitones) {
    final clamped = semitones.clamp(-6.0, 6.0);
    return _player.setPitch(pow(2, clamped / 12).toDouble());
  }

  /// The Android audio session the player renders into (for the visualizer).
  Stream<int?> get audioSessionIdStream => _player.androidAudioSessionIdStream;

  // ---------------------------------------------------------------------------
  // A-B repeat
  // ---------------------------------------------------------------------------

  final BehaviorSubject<ABRepeat> _abRepeat = BehaviorSubject<ABRepeat>.seeded(
    ABRepeat.off,
  );
  StreamSubscription<Duration>? _abWatcher;

  Stream<ABRepeat> get abRepeatStream => _abRepeat.stream;

  /// Off -> set A here -> set B here (loop starts) -> off.
  Future<void> cycleABRepeat() async {
    final current = _abRepeat.value;
    final position = _player.position;
    if (current.a == null) {
      _abRepeat.add(ABRepeat(a: position));
    } else if (current.b == null) {
      // B must come after A; a tap before A starts over from here.
      if (position <= current.a! + const Duration(milliseconds: 500)) {
        _abRepeat.add(ABRepeat(a: position));
        return;
      }
      _setAB(current.a!, position);
      await _player.seek(current.a);
    } else {
      clearABRepeat();
    }
  }

  /// Starts looping [a]..[b] and jumps to [a].
  Future<void> setABRepeat(Duration a, Duration b) async {
    if (b <= a) return;
    _setAB(a, b);
    await _player.seek(a);
  }

  /// Sets both points at once (dragging markers on the seek ring).
  void _setAB(Duration a, Duration b) {
    _abRepeat.add(ABRepeat(a: a, b: b));
    _abWatcher ??= _player
        .createPositionStream(
          steps: 2000,
          minPeriod: const Duration(milliseconds: 20),
          maxPeriod: const Duration(milliseconds: 100),
        )
        .listen((position) {
          final ab = _abRepeat.value;
          if (ab.isLooping && position >= ab.b!) unawaited(_player.seek(ab.a));
        });
  }

  void clearABRepeat() {
    _abWatcher?.cancel();
    _abWatcher = null;
    if (_abRepeat.value != ABRepeat.off) _abRepeat.add(ABRepeat.off);
  }

  Stream<bool> get shuffleEnabledStream => _player.shuffleModeEnabledStream;
  Stream<LoopMode> get loopModeStream => _player.loopModeStream;

  /// Stream of player errors (unsupported or unreadable files).
  Stream<PlayerException> get errorStream => _player.errorStream;

  bool get hasQueue => _player.audioSources.isNotEmpty;

  // ---------------------------------------------------------------------------
  // Queue loading.
  // ---------------------------------------------------------------------------

  /// Replaces the queue with [items] and optionally starts playback.
  ///
  /// [initialIndex] is an index into [items]. When [shuffle] is true the queue
  /// is shuffled with the initial item first; when null the current shuffle
  /// setting is kept.
  Future<void> loadQueue(
    List<MediaItem> items, {
    int initialIndex = 0,
    Duration initialPosition = Duration.zero,
    bool autoPlay = true,
    bool? shuffle,
  }) async {
    if (items.isEmpty) {
      await stop();
      return;
    }
    final start = initialIndex.clamp(0, items.length - 1);
    final wantShuffle = shuffle ?? _player.shuffleModeEnabled;
    // A shuffled queue is shuffled before loading, so the native player gets
    // the shuffled order together with the songs.
    _shuffleOrder = QueueShuffleOrder(
      shuffleOnLoadAround: wantShuffle ? start : null,
    );
    try {
      await _player.setAudioSources(
        items.map((i) => i.toAudioSource()).toList(),
        initialIndex: start,
        initialPosition: initialPosition,
        shuffleOrder: _shuffleOrder,
      );
    } on PlayerInterruptedException {
      // A newer loadQueue call replaced this one; nothing left to do.
      return;
    } on PlayerException catch (e) {
      debugPrint('PlaySir: failed to load queue: ${e.code} ${e.message}');
    }
    if (wantShuffle != _player.shuffleModeEnabled) {
      await _player.setShuffleModeEnabled(wantShuffle);
    }
    if (autoPlay) unawaited(play());
  }

  /// Inserts [items] right after the current track ("Play Next").
  Future<void> playNext(List<MediaItem> items) async {
    if (items.isEmpty) return;
    final current = _player.currentIndex;
    if (!hasQueue || current == null) {
      await loadQueue(items);
      return;
    }
    if (_player.shuffleModeEnabled) {
      final playPos = _player.effectiveIndices.indexOf(current);
      _shuffleOrder.placeNextInsertAt(playPos + 1);
    }
    await _player.insertAudioSources(
      current + 1,
      items.map((i) => i.toAudioSource()).toList(),
    );
  }

  /// Appends [items] to the end of the play order ("Add to Queue").
  Future<void> addToQueue(List<MediaItem> items) async {
    if (items.isEmpty) return;
    if (!hasQueue) {
      await loadQueue(items, autoPlay: false);
      return;
    }
    await _player.addAudioSources(items.map((i) => i.toAudioSource()).toList());
  }

  /// Moves the item at play position [from] so it ends at play position [to].
  Future<void> moveQueueItem(int from, int to) async {
    final length = _player.audioSources.length;
    if (from == to || from < 0 || to < 0 || from >= length || to >= length) {
      return;
    }
    if (!_player.shuffleModeEnabled) {
      await _player.moveAudioSource(from, to);
      return;
    }
    // Shuffled: keep the loading order, only reposition within the play order.
    final sequenceIndex = _player.effectiveIndices[from];
    _shuffleOrder.placeNextInsertAt(to);
    await _player.moveAudioSource(sequenceIndex, sequenceIndex);
  }

  /// Play-order position of the current track, or null with an empty queue.
  int? get currentQueuePosition {
    final current = _player.currentIndex;
    if (current == null || !hasQueue) return null;
    if (!_player.shuffleModeEnabled) return current;
    final pos = _player.effectiveIndices.indexOf(current);
    return pos < 0 ? null : pos;
  }

  int _sequenceIndexForPosition(int position) => _player.shuffleModeEnabled
      ? _player.effectiveIndices[position]
      : position;

  // ---------------------------------------------------------------------------
  // audio_service overrides: queue.
  // ---------------------------------------------------------------------------

  @override
  Future<void> addQueueItem(MediaItem mediaItem) => addToQueue([mediaItem]);

  @override
  Future<void> addQueueItems(List<MediaItem> mediaItems) =>
      addToQueue(mediaItems);

  @override
  Future<void> insertQueueItem(int index, MediaItem mediaItem) async {
    final length = _player.audioSources.length;
    if (!hasQueue) {
      await loadQueue([mediaItem], autoPlay: false);
      return;
    }
    final position = index.clamp(0, length);
    if (_player.shuffleModeEnabled) {
      _shuffleOrder.placeNextInsertAt(position);
      // Loading order is irrelevant while shuffled; append keeps it stable.
      await _player.insertAudioSource(length, mediaItem.toAudioSource());
    } else {
      await _player.insertAudioSource(position, mediaItem.toAudioSource());
    }
  }

  @override
  Future<void> updateQueue(List<MediaItem> queue) =>
      loadQueue(queue, autoPlay: _player.playing);

  @override
  Future<void> removeQueueItemAt(int index) async {
    if (index < 0 || index >= _player.audioSources.length) return;
    await _player.removeAudioSourceAt(_sequenceIndexForPosition(index));
  }

  @override
  Future<void> removeQueueItem(MediaItem mediaItem) async {
    final index = queue.value.indexWhere((m) => m.id == mediaItem.id);
    if (index >= 0) await removeQueueItemAt(index);
  }

  @override
  Future<void> skipToQueueItem(int index) async {
    if (index < 0 || index >= _player.audioSources.length) return;
    await _player.seek(Duration.zero, index: _sequenceIndexForPosition(index));
  }

  // ---------------------------------------------------------------------------
  // audio_service overrides: transport.
  // ---------------------------------------------------------------------------

  @override
  Future<void> play() async {
    if (!hasQueue) return;
    await _player.play();
  }

  @override
  Future<void> pause() => _player.pause();

  @override
  Future<void> seek(Duration position) => _player.seek(position);

  @override
  Future<void> skipToNext() => _player.seekToNext();

  /// Restarts the track if more than 3 s in, otherwise goes to the previous one.
  @override
  Future<void> skipToPrevious() async {
    if (_player.position > const Duration(seconds: 3) || !_player.hasPrevious) {
      await _player.seek(Duration.zero);
    } else {
      await _player.seekToPrevious();
    }
  }

  @override
  Future<void> setSpeed(double speed) =>
      _player.setSpeed(speed.clamp(0.5, 2.0));

  @override
  Future<void> setRepeatMode(AudioServiceRepeatMode repeatMode) =>
      _player.setLoopMode(switch (repeatMode) {
        AudioServiceRepeatMode.none => LoopMode.off,
        AudioServiceRepeatMode.one => LoopMode.one,
        AudioServiceRepeatMode.all ||
        AudioServiceRepeatMode.group => LoopMode.all,
      });

  /// Cycles Off -> All -> One -> Off, the order used by the repeat button.
  Future<void> cycleRepeatMode() => setRepeatMode(switch (_player.loopMode) {
    LoopMode.off => AudioServiceRepeatMode.all,
    LoopMode.all => AudioServiceRepeatMode.one,
    LoopMode.one => AudioServiceRepeatMode.none,
  });

  @override
  Future<void> setShuffleMode(AudioServiceShuffleMode shuffleMode) async {
    final enable = shuffleMode != AudioServiceShuffleMode.none;
    if (enable == _player.shuffleModeEnabled) return;
    if (enable && hasQueue) {
      await _player.shuffle();
      await _pushShuffleOrderToNative();
    }
    await _player.setShuffleModeEnabled(enable);
  }

  /// just_audio's Android player ignores [AudioPlayer.shuffle]'s new order for
  /// the top-level queue (it only applies it to nested playlists), so the
  /// native side would keep playing in the old order. A no-op move of the
  /// current track sends the full order along with it; placing the re-insert
  /// at the same play position keeps the order unchanged.
  Future<void> _pushShuffleOrderToNative() async {
    final current = _player.currentIndex ?? 0;
    if (current >= _player.audioSources.length) return;
    final position = _shuffleOrder.indices.indexOf(current);
    if (position < 0) return;
    _shuffleOrder.placeNextInsertAt(position);
    await _player.moveAudioSource(current, current);
  }

  /// Turns shuffle mode on without reshuffling: the current loading order
  /// becomes the play order. Used when restoring a saved (already shuffled)
  /// queue.
  Future<void> enableShuffleKeepingOrder() =>
      _player.setShuffleModeEnabled(true);

  Future<void> toggleShuffle() => setShuffleMode(
    _player.shuffleModeEnabled
        ? AudioServiceShuffleMode.none
        : AudioServiceShuffleMode.all,
  );

  @override
  Future<void> stop() async {
    await sleepTimer.cancel();
    await _player.stop();
    await listeningTracker.flush();
    await super.stop();
  }

  /// When the app is swiped away from recents, keep playing if music is on,
  /// otherwise release the service so no idle notification lingers.
  @override
  Future<void> onTaskRemoved() async {
    if (!_player.playing) await stop();
  }

  @override
  Future<void> onNotificationDeleted() => stop();

  // ---------------------------------------------------------------------------
  // Custom actions (reachable from other isolates / platform via customAction).
  // ---------------------------------------------------------------------------

  static const String actionSleepTimer = 'sleepTimer';
  static const String actionSleepTimerEndOfTrack = 'sleepTimerEndOfTrack';
  static const String actionCancelSleepTimer = 'cancelSleepTimer';
  static const String actionMoveQueueItem = 'moveQueueItem';
  static const String actionPlayNext = 'playNext';

  @override
  Future<dynamic> customAction(
    String name, [
    Map<String, dynamic>? extras,
  ]) async {
    switch (name) {
      case actionSleepTimer:
        final minutes = (extras?['minutes'] as num?)?.toDouble() ?? 0;
        await sleepTimer.start(
          Duration(milliseconds: (minutes * 60000).round()),
        );
      case actionSleepTimerEndOfTrack:
        await sleepTimer.startEndOfTrack();
      case actionCancelSleepTimer:
        await sleepTimer.cancel();
      case actionMoveQueueItem:
        await moveQueueItem(extras!['from'] as int, extras['to'] as int);
      case actionPlayNext:
        final item = extras?['mediaItem'];
        if (item is MediaItem) await playNext([item]);
      default:
        return super.customAction(name, extras);
    }
    return null;
  }

  Future<void> _onSleepTimerExpired(SleepTimerMode mode) async {
    await _player.pause();
    // In end-of-track mode gapless playback has already started the next
    // track (silently, at zero volume); rewind it so resuming starts cleanly.
    if (mode == SleepTimerMode.endOfTrack &&
        _player.processingState != ProcessingState.completed) {
      await _player.seek(Duration.zero);
    }
  }

  // ---------------------------------------------------------------------------
  // Player -> audio_service state.
  // ---------------------------------------------------------------------------

  void _bindPlayerToService() {
    // Playback state: anything that changes controls, position or modes.
    _subscriptions.add(
      Rx.merge<Object?>([
        _player.playbackEventStream,
        _player.playingStream,
        _player.loopModeStream,
        _player.shuffleModeEnabledStream,
        _player.speedStream,
      ]).listen(
        (_) => playbackState.add(_buildPlaybackState()),
        onError: (Object error, StackTrace stack) {
          debugPrint('PlaySir: playback error: $error');
          playbackState.add(
            _buildPlaybackState().copyWith(
              processingState: AudioProcessingState.error,
              errorMessage: error.toString(),
            ),
          );
        },
      ),
    );

    // Queue in play order (shuffle-aware).
    _subscriptions.add(
      _player.sequenceStateStream.listen((state) {
        final effective = state.effectiveSequence;
        queue.add(effective.map((s) => s.mediaItem).toList(growable: false));
      }),
    );

    // Current media item, with the real decoded duration once known.
    _subscriptions.add(
      Rx.combineLatest2<SequenceState, Duration?, MediaItem?>(
        _player.sequenceStateStream,
        _player.durationStream,
        (state, duration) {
          final item = state.currentSource?.mediaItem;
          if (item == null) return null;
          if (duration == null || duration == item.duration) return item;
          return item.copyWith(duration: duration);
        },
      ).distinct().listen(mediaItem.add),
    );

    // A-B points belong to one track; a new track starts without them.
    _subscriptions.add(
      mediaItem
          .map((item) => item?.id)
          .distinct()
          .skip(1)
          .listen((_) => clearABRepeat()),
    );

    // Release the native player when the queue ends with repeat off.
    _subscriptions.add(
      _player.processingStateStream.listen((state) {
        if (state == ProcessingState.completed &&
            _player.loopMode == LoopMode.off) {
          unawaited(_player.pause().then((_) => _player.seek(Duration.zero)));
        }
      }),
    );
  }

  PlaybackState _buildPlaybackState() {
    final playing = _player.playing;
    return playbackState.value.copyWith(
      controls: [
        MediaControl.skipToPrevious,
        if (playing) MediaControl.pause else MediaControl.play,
        MediaControl.skipToNext,
      ],
      systemActions: const {
        MediaAction.seek,
        MediaAction.seekForward,
        MediaAction.seekBackward,
        MediaAction.playPause,
        MediaAction.skipToQueueItem,
        MediaAction.setRepeatMode,
        MediaAction.setShuffleMode,
        MediaAction.setSpeed,
      },
      androidCompactActionIndices: const [0, 1, 2],
      processingState: switch (_player.processingState) {
        ProcessingState.idle => AudioProcessingState.idle,
        ProcessingState.loading => AudioProcessingState.loading,
        ProcessingState.buffering => AudioProcessingState.buffering,
        ProcessingState.ready => AudioProcessingState.ready,
        ProcessingState.completed => AudioProcessingState.completed,
      },
      playing: playing,
      updatePosition: _player.position,
      bufferedPosition: _player.bufferedPosition,
      speed: _player.speed,
      queueIndex: currentQueuePosition,
      repeatMode: switch (_player.loopMode) {
        LoopMode.off => AudioServiceRepeatMode.none,
        LoopMode.one => AudioServiceRepeatMode.one,
        LoopMode.all => AudioServiceRepeatMode.all,
      },
      shuffleMode: _player.shuffleModeEnabled
          ? AudioServiceShuffleMode.all
          : AudioServiceShuffleMode.none,
    );
  }

  /// Releases every resource. Only needed in tests; in the app the handler
  /// lives as long as the process.
  Future<void> dispose() async {
    for (final s in _subscriptions) {
      await s.cancel();
    }
    clearABRepeat();
    await _abRepeat.close();
    await sleepTimer.dispose();
    await listeningTracker.dispose();
    await _player.dispose();
  }
}
