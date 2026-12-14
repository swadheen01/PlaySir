import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:rxdart/rxdart.dart';

import '../audio/playsir_audio_handler.dart';
import 'native_bridge.dart';

/// Keeps the Android home-screen widget in step with the player and routes
/// its buttons to the audio handler.
class HomeWidgetSync {
  HomeWidgetSync(this._handler);

  final PlaySirAudioHandler _handler;
  StreamSubscription<void>? _subscription;

  void start() {
    final bridge = NativeBridge.instance;
    if (!bridge.isAndroid) return;

    bridge.setWidgetActionHandler((action) async {
      switch (action) {
        case 'playPause':
          if (_handler.playbackState.value.playing) {
            await _handler.pause();
          } else {
            await _handler.play();
          }
        case 'next':
          await _handler.skipToNext();
        case 'previous':
          await _handler.skipToPrevious();
      }
    });

    _subscription =
        Rx.combineLatest2<MediaItem?, bool, (MediaItem?, bool)>(
              _handler.mediaItem,
              _handler.playbackState.map((s) => s.playing).distinct(),
              (item, playing) => (item, playing),
            )
            .distinct(
              (a, b) =>
                  a.$2 == b.$2 &&
                  a.$1?.id == b.$1?.id &&
                  a.$1?.title == b.$1?.title &&
                  a.$1?.artist == b.$1?.artist &&
                  a.$1?.artUri == b.$1?.artUri,
            )
            .listen((state) {
              final (item, playing) = state;
              final art = item?.artUri;
              unawaited(
                bridge.updateWidget(
                  title: item?.title,
                  artist: item?.artist,
                  artPath: art != null && art.isScheme('file')
                      ? art.toFilePath()
                      : null,
                  playing: playing,
                ),
              );
            });
  }

  Future<void> dispose() async => _subscription?.cancel();
}
