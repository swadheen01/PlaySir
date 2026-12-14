import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/audio/audio_engine.dart';
import '../core/audio/audio_providers.dart';
import '../core/audio/equalizer_controller.dart';
import '../core/audio/playback_session_store.dart';
import '../core/database/app_database.dart';
import '../core/database/database_providers.dart';
import '../core/database/song_repository.dart';
import '../core/database/stats_recorder.dart';
import '../core/platform/home_widget_sync.dart';
import '../core/settings/app_settings.dart';

/// Opens storage and the audio engine and wires them into a provider
/// container. Runs while the splash animation plays.
Future<ProviderContainer> startPlaySir() async {
  final (prefs, database, audioHandler) = await (
    SharedPreferences.getInstance(),
    AppDatabase.open(),
    initAudioEngine(),
  ).wait;

  // Connect the engine's listening tracker to the database.
  final songs = SongRepository(database);
  final recorder = DbStatsRecorder(
    songs,
    initialLifetimeMs: await songs.lifetimeListenedMs(),
  );
  audioHandler.listeningTracker.recorder = recorder;

  final container = ProviderContainer(
    overrides: [
      sharedPreferencesProvider.overrideWithValue(prefs),
      appDatabaseProvider.overrideWithValue(database),
      audioHandlerProvider.overrideWithValue(audioHandler),
      statsRecorderProvider.overrideWithValue(recorder),
    ],
  );
  recorder.onChanged = () =>
      container.read(statsRevisionProvider.notifier).bump();

  // Apply the saved equalizer as soon as the player is ready.
  container.read(equalizerProvider);

  // Bring back the last queue (paused) in the background.
  final session = PlaybackSessionStore(prefs: prefs, handler: audioHandler);
  unawaited(session.restore(songs).whenComplete(session.attach));

  // Home-screen widget: show the current song and handle its buttons.
  HomeWidgetSync(audioHandler).start();

  return container;
}
