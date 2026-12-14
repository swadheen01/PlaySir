import 'package:audio_service/audio_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio/just_audio.dart';

import 'playsir_audio_handler.dart';
import 'sleep_timer.dart';

/// The audio engine. Overridden in `main()` with the instance returned by
/// `initAudioEngine()`; reading it without that override is a setup error.
final audioHandlerProvider = Provider<PlaySirAudioHandler>(
  (ref) => throw StateError(
    'audioHandlerProvider must be overridden with the initialized handler',
  ),
);

/// Full audio_service playback state (playing, processing, modes, queue index).
final playbackStateProvider = StreamProvider<PlaybackState>(
  (ref) => ref.watch(audioHandlerProvider).playbackState,
);

/// True while audio is playing. Cheap to watch for play/pause buttons.
final isPlayingProvider = Provider<bool>(
  (ref) => ref.watch(playbackStateProvider).value?.playing ?? false,
);

/// The track that is loaded right now, or null when the queue is empty.
final currentMediaItemProvider = StreamProvider<MediaItem?>(
  (ref) => ref.watch(audioHandlerProvider).mediaItem,
);

/// The active queue in play order (shuffle-aware).
final queueProvider = StreamProvider<List<MediaItem>>(
  (ref) => ref.watch(audioHandlerProvider).queue,
);

/// Play-order position of the current track inside [queueProvider].
final currentQueuePositionProvider = Provider<int?>(
  (ref) => ref.watch(playbackStateProvider).value?.queueIndex,
);

/// Position / buffered / duration for seek bars. Auto-disposed so the 200 ms
/// position ticks stop when no seek bar is on screen.
final positionDataProvider = StreamProvider.autoDispose<PositionData>(
  (ref) => ref.watch(audioHandlerProvider).positionDataStream,
);

final shuffleEnabledProvider = StreamProvider<bool>(
  (ref) => ref.watch(audioHandlerProvider).shuffleEnabledStream,
);

final loopModeProvider = StreamProvider<LoopMode>(
  (ref) => ref.watch(audioHandlerProvider).loopModeStream,
);

final playbackSpeedProvider = StreamProvider<double>(
  (ref) => ref.watch(audioHandlerProvider).speedStream,
);

/// Pitch shift in semitones (0 = original key).
final pitchSemitonesProvider = StreamProvider<double>(
  (ref) => ref.watch(audioHandlerProvider).pitchSemitonesStream,
);

/// A-B repeat points of the current track.
final abRepeatProvider = StreamProvider<ABRepeat>(
  (ref) => ref.watch(audioHandlerProvider).abRepeatStream,
);

/// Android audio session of the player (null until playback starts).
final audioSessionIdProvider = StreamProvider<int?>(
  (ref) => ref.watch(audioHandlerProvider).audioSessionIdStream,
);

/// Live sleep-timer countdown driven by the handler.
final sleepTimerProvider = StreamProvider<SleepTimerState>(
  (ref) => ref.watch(audioHandlerProvider).sleepTimer.stream,
);

/// Audible time listened since the app process started.
final sessionListeningTimeProvider = StreamProvider<Duration>(
  (ref) => ref.watch(audioHandlerProvider).listeningTracker.sessionTotalStream,
);
