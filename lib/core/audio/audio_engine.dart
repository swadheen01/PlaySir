import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';

import 'playsir_audio_handler.dart';

/// Configures the audio session and starts the background audio service.
///
/// Call once from `main()` before `runApp`. The returned handler is the single
/// engine instance; the UI gets it through `audioHandlerProvider`.
Future<PlaySirAudioHandler> initAudioEngine() async {
  // Music playback category: claims audio focus, pauses for calls, ducks or
  // pauses for transient sounds (navigation prompts, notifications) and pauses
  // when headphones are unplugged. just_audio reacts to these session events.
  final session = await AudioSession.instance;
  await session.configure(const AudioSessionConfiguration.music());

  return AudioService.init<PlaySirAudioHandler>(
    builder: PlaySirAudioHandler.new,
    config: const AudioServiceConfig(
      androidNotificationChannelId: 'com.playsir.playsir.playback',
      androidNotificationChannelName: 'Playback',
      androidNotificationChannelDescription:
          'Media controls for the song that is playing',
      // The notification can be swiped away only while paused.
      androidNotificationOngoing: true,
      androidStopForegroundOnPause: true,
      // White silhouette of the PlaySir logo for the status bar.
      androidNotificationIcon: 'drawable/ic_stat_playsir',
      androidNotificationClickStartsActivity: true,
      androidResumeOnClick: true,
      // Large embedded covers are downscaled before reaching the media session.
      artDownscaleWidth: 512,
      artDownscaleHeight: 512,
      fastForwardInterval: Duration(seconds: 10),
      rewindInterval: Duration(seconds: 10),
    ),
  );
}
