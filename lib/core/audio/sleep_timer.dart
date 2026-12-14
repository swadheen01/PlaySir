import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';
import 'package:rxdart/rxdart.dart';

enum SleepTimerMode { off, duration, endOfTrack }

@immutable
class SleepTimerState {
  const SleepTimerState({
    this.mode = SleepTimerMode.off,
    this.endsAt,
    this.remaining,
    this.isFading = false,
  });

  static const SleepTimerState inactive = SleepTimerState();

  final SleepTimerMode mode;

  /// Wall-clock deadline for [SleepTimerMode.duration]; null otherwise.
  final DateTime? endsAt;

  /// Real time left until playback pauses, or null while unknown
  /// (end-of-track mode before the track duration is loaded).
  final Duration? remaining;

  /// True during the final fade-out window.
  final bool isFading;

  bool get isActive => mode != SleepTimerMode.off;

  @override
  bool operator ==(Object other) =>
      other is SleepTimerState &&
      other.mode == mode &&
      other.endsAt == endsAt &&
      other.remaining?.inSeconds == remaining?.inSeconds &&
      other.isFading == isFading;

  @override
  int get hashCode => Object.hash(mode, endsAt, remaining?.inSeconds, isFading);
}

/// Background-safe sleep timer owned by the audio handler.
///
/// It lives next to the player rather than in the widget tree, so it keeps
/// running while the screen is off or the UI is detached. Deadlines are
/// absolute timestamps: a delayed tick never extends the timer, it only
/// catches up on the next one.
///
/// During the last [fadeDuration] the player volume ramps linearly to zero,
/// then [onExpire] pauses playback and the original volume is restored so the
/// next manual play starts at normal loudness.
class SleepTimer {
  SleepTimer({
    required this._player,
    required this._onExpire,
    this.fadeDuration = const Duration(seconds: 10),
    this.tickInterval = const Duration(milliseconds: 250),
  });

  final AudioPlayer _player;
  final Future<void> Function(SleepTimerMode mode) _onExpire;
  final Duration fadeDuration;
  final Duration tickInterval;

  final BehaviorSubject<SleepTimerState> _state =
      BehaviorSubject<SleepTimerState>.seeded(SleepTimerState.inactive);

  Timer? _ticker;
  StreamSubscription<PositionDiscontinuity>? _discontinuitySub;
  StreamSubscription<ProcessingState>? _processingSub;
  double? _volumeBeforeFade;
  bool _expiring = false;

  ValueStream<SleepTimerState> get stream => _state.stream;
  SleepTimerState get state => _state.value;

  /// Pauses playback after [duration] of real time.
  Future<void> start(Duration duration) async {
    await cancel();
    if (duration <= Duration.zero) return;
    final endsAt = DateTime.now().add(duration);
    _emit(
      SleepTimerState(
        mode: SleepTimerMode.duration,
        endsAt: endsAt,
        remaining: duration,
      ),
    );
    _ticker = Timer.periodic(tickInterval, (_) => _tickDuration(endsAt));
  }

  /// Pauses playback when the current track finishes.
  Future<void> startEndOfTrack() async {
    await cancel();
    _emit(const SleepTimerState(mode: SleepTimerMode.endOfTrack));
    _ticker = Timer.periodic(tickInterval, (_) => _tickEndOfTrack());
    _discontinuitySub = _player.positionDiscontinuityStream
        .where((d) => d.reason == PositionDiscontinuityReason.autoAdvance)
        .listen((_) => _expire());
    _processingSub = _player.processingStateStream
        .where((s) => s == ProcessingState.completed)
        .listen((_) => _expire());
    _tickEndOfTrack();
  }

  /// Stops the countdown and restores the volume if a fade had started.
  Future<void> cancel() async {
    _stopWatching();
    await _restoreVolume();
    _emit(SleepTimerState.inactive);
  }

  Future<void> dispose() async {
    _stopWatching();
    await _restoreVolume();
    await _state.close();
  }

  void _tickDuration(DateTime endsAt) {
    final remaining = endsAt.difference(DateTime.now());
    if (remaining <= Duration.zero) {
      _expire();
      return;
    }
    final fading = remaining <= fadeDuration;
    if (fading) _applyFade(remaining);
    _emit(
      SleepTimerState(
        mode: SleepTimerMode.duration,
        endsAt: endsAt,
        remaining: remaining,
        isFading: fading,
      ),
    );
  }

  void _tickEndOfTrack() {
    final duration = _player.duration;
    if (duration == null || duration == Duration.zero) {
      _emit(const SleepTimerState(mode: SleepTimerMode.endOfTrack));
      return;
    }
    final speed = _player.speed <= 0 ? 1.0 : _player.speed;
    final mediaLeft = duration - _player.position;
    final remaining = Duration(
      microseconds: (mediaLeft.inMicroseconds / speed).round(),
    );
    final clamped = remaining.isNegative ? Duration.zero : remaining;
    // Only fade while actually playing: a paused track near its end must not
    // silently drop to zero volume.
    final fading = clamped <= fadeDuration && _player.playing;
    if (fading) _applyFade(clamped);
    _emit(
      SleepTimerState(
        mode: SleepTimerMode.endOfTrack,
        remaining: clamped,
        isFading: fading,
      ),
    );
  }

  void _applyFade(Duration remaining) {
    _volumeBeforeFade ??= _player.volume;
    final fraction = (remaining.inMilliseconds / fadeDuration.inMilliseconds)
        .clamp(0.0, 1.0);
    _player.setVolume(_volumeBeforeFade! * fraction);
  }

  Future<void> _expire() async {
    if (_expiring) return;
    _expiring = true;
    final mode = _state.value.mode;
    _stopWatching();
    try {
      // Make sure the last fade step lands on silence before pausing.
      if (_volumeBeforeFade != null) await _player.setVolume(0);
      await _onExpire(mode);
    } finally {
      await _restoreVolume();
      _emit(SleepTimerState.inactive);
      _expiring = false;
    }
  }

  Future<void> _restoreVolume() async {
    final original = _volumeBeforeFade;
    _volumeBeforeFade = null;
    if (original != null) await _player.setVolume(original);
  }

  void _stopWatching() {
    _ticker?.cancel();
    _ticker = null;
    _discontinuitySub?.cancel();
    _discontinuitySub = null;
    _processingSub?.cancel();
    _processingSub = null;
  }

  void _emit(SleepTimerState next) {
    if (_state.isClosed) return;
    if (_state.value != next) _state.add(next);
  }
}
