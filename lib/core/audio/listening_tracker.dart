import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';
import 'package:rxdart/rxdart.dart';

import 'media_item_x.dart';

/// Persistence target for listening statistics, implemented by the database
/// layer. Calls are batched by [ListeningTracker], so implementations can do a
/// plain write per call.
abstract interface class ListeningStatsRecorder {
  /// Adds [listened] real playback time to the lifetime total and to the song
  /// identified by [mediaId] (the file path, see [buildMediaItem]).
  Future<void> addListeningTime(String mediaId, Duration listened);

  /// Records one qualified play (the listener passed the skip threshold).
  Future<void> recordQualifiedPlay(String mediaId);
}

/// Measures how long audio is *actually* audible and decides when a play counts.
///
/// * Time is measured with a [Stopwatch] that runs only while the player is
///   playing and ready. Paused, buffering, idle and completed states are not
///   counted, and seeking does not inflate the total.
/// * A play qualifies once the listener has heard [minimumListen] of the
///   current play-through, or [minimumFraction] of the track if that is shorter,
///   so accidental skips never raise a song's play count.
/// * Totals are flushed to the [recorder] periodically, on pause and on track
///   change; while no recorder is attached they are buffered, not lost.
class ListeningTracker {
  ListeningTracker(
    this._player, {
    this.minimumListen = const Duration(seconds: 30),
    this.minimumFraction = 0.5,
    this.flushInterval = const Duration(seconds: 15),
  }) {
    _subscriptions
      ..add(_player.playerStateStream.listen(_onPlayerState))
      ..add(
        _player.sequenceStateStream
            .map((s) => s.currentSource?.tag as MediaItem?)
            .distinct((a, b) => a?.id == b?.id)
            .listen(_onTrackChanged),
      )
      ..add(
        _player.positionDiscontinuityStream
            .where(_isRepeatOfSameTrack)
            .listen((_) => _startNewPlayThrough()),
      );
  }

  final AudioPlayer _player;
  final Duration minimumListen;
  final double minimumFraction;
  final Duration flushInterval;

  final List<StreamSubscription<dynamic>> _subscriptions = [];
  final Stopwatch _stopwatch = Stopwatch();
  final Map<String, Duration> _pendingTime = {};
  final List<String> _pendingPlays = [];
  final BehaviorSubject<Duration> _sessionTotal =
      BehaviorSubject<Duration>.seeded(Duration.zero);

  ListeningStatsRecorder? _recorder;
  Timer? _ticker;
  MediaItem? _current;
  Duration _currentPlayThrough = Duration.zero;
  bool _currentCounted = false;
  DateTime _lastFlush = DateTime.now();
  Future<void>? _flushing;

  /// Total audible time since the app started (flushed or not), for live UI.
  ValueStream<Duration> get sessionTotalStream => _sessionTotal.stream;

  /// Audible time not yet written to the recorder. Add this to the persisted
  /// lifetime total to display an exact, live counter.
  Duration get unflushedTime =>
      _pendingTime.values.fold(Duration.zero, (a, b) => a + b) +
      _stopwatch.elapsed;

  ListeningStatsRecorder? get recorder => _recorder;

  set recorder(ListeningStatsRecorder? value) {
    _recorder = value;
    if (value != null) unawaited(flush());
  }

  bool get _isAudible =>
      _player.playing && _player.processingState == ProcessingState.ready;

  void _onPlayerState(PlayerState state) {
    final audible =
        state.playing && state.processingState == ProcessingState.ready;
    if (audible && !_stopwatch.isRunning) {
      _stopwatch.start();
      _ticker ??= Timer.periodic(const Duration(seconds: 1), (_) => _onTick());
    } else if (!audible && _stopwatch.isRunning) {
      _commitElapsed();
      _ticker?.cancel();
      _ticker = null;
      unawaited(flush());
    }
  }

  void _onTick() {
    _commitElapsed();
    if (DateTime.now().difference(_lastFlush) >= flushInterval) {
      unawaited(flush());
    }
  }

  void _onTrackChanged(MediaItem? item) {
    _commitElapsed();
    _current = item;
    _resetPlayThrough();
    unawaited(flush());
  }

  bool _isRepeatOfSameTrack(PositionDiscontinuity d) =>
      d.reason == PositionDiscontinuityReason.autoAdvance &&
      d.previousEvent.currentIndex == d.event.currentIndex;

  /// Called when the same track starts over (repeat-one), so a second full
  /// listen counts as a second play.
  void _startNewPlayThrough() {
    _commitElapsed();
    _resetPlayThrough();
  }

  void _resetPlayThrough() {
    _currentPlayThrough = Duration.zero;
    _currentCounted = false;
  }

  /// Moves the stopwatch reading into the pending buckets and checks the
  /// play-count threshold. The stopwatch keeps running if audio is audible.
  void _commitElapsed() {
    final elapsed = _stopwatch.elapsed;
    _stopwatch.reset();
    if (!_isAudible) _stopwatch.stop();
    final item = _current;
    if (item == null || elapsed <= Duration.zero) return;

    _pendingTime.update(item.id, (d) => d + elapsed, ifAbsent: () => elapsed);
    _sessionTotal.add(_sessionTotal.value + elapsed);
    _currentPlayThrough += elapsed;

    if (!_currentCounted && _currentPlayThrough >= _threshold(item)) {
      _currentCounted = true;
      _pendingPlays.add(item.id);
    }
  }

  Duration _threshold(MediaItem item) {
    final duration = _player.duration ?? item.duration;
    if (duration == null || duration <= Duration.zero) return minimumListen;
    final half = Duration(
      milliseconds: (duration.inMilliseconds * minimumFraction).round(),
    );
    return half < minimumListen ? half : minimumListen;
  }

  /// Writes buffered time and plays to the recorder. Safe to call often:
  /// concurrent calls are serialized and failed writes are retried later.
  Future<void> flush() {
    final running = _flushing;
    if (running != null) return running.then((_) => _flushOnce());
    return _flushing = _flushOnce().whenComplete(() => _flushing = null);
  }

  Future<void> _flushOnce() async {
    final recorder = _recorder;
    if (recorder == null) return;
    if (_stopwatch.isRunning) _commitElapsed();
    _lastFlush = DateTime.now();

    final times = Map<String, Duration>.of(_pendingTime);
    final plays = List<String>.of(_pendingPlays);
    _pendingTime.clear();
    _pendingPlays.clear();

    for (final entry in times.entries) {
      try {
        await recorder.addListeningTime(entry.key, entry.value);
      } catch (error, stack) {
        _pendingTime.update(
          entry.key,
          (d) => d + entry.value,
          ifAbsent: () => entry.value,
        );
        debugPrint('ListeningTracker: failed to save time: $error\n$stack');
      }
    }
    for (final mediaId in plays) {
      try {
        await recorder.recordQualifiedPlay(mediaId);
      } catch (error, stack) {
        _pendingPlays.add(mediaId);
        debugPrint('ListeningTracker: failed to save play: $error\n$stack');
      }
    }
  }

  Future<void> dispose() async {
    _commitElapsed();
    _ticker?.cancel();
    for (final s in _subscriptions) {
      await s.cancel();
    }
    await flush();
    await _sessionTotal.close();
  }
}
