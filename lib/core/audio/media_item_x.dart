import 'package:audio_service/audio_service.dart';
import 'package:just_audio/just_audio.dart';

/// Keys stored in [MediaItem.extras]. Extras must hold platform-channel-safe
/// values (String, int, double, bool) because audio_service forwards them to
/// the native media session.
abstract final class MediaExtras {
  static const String filePath = 'filePath';
  static const String songId = 'songId';
}

extension PlaySirMediaItem on MediaItem {
  /// Absolute path of the audio file on device storage.
  String get filePath => extras?[MediaExtras.filePath] as String? ?? id;

  /// Database id of the song, or null for items built outside the library.
  int? get songId => extras?[MediaExtras.songId] as int?;

  /// Builds the just_audio source for this item, tagged with the item itself
  /// so the handler can map the player's sequence back to [MediaItem]s.
  AudioSource toAudioSource() => AudioSource.file(filePath, tag: this);
}

extension PlaySirAudioSource on IndexedAudioSource {
  MediaItem get mediaItem => tag as MediaItem;
}

/// Creates a [MediaItem] for a file on disk.
///
/// The media id is the file path: it is unique, stable across rescans and lets
/// the stats layer resolve the song even before the database id is known.
MediaItem buildMediaItem({
  required String filePath,
  required String title,
  int? songId,
  String? artist,
  String? album,
  String? genre,
  Duration? duration,
  Uri? artUri,
}) {
  return MediaItem(
    id: filePath,
    title: title,
    artist: artist,
    album: album,
    genre: genre,
    duration: duration,
    artUri: artUri,
    extras: <String, dynamic>{
      MediaExtras.filePath: filePath,
      MediaExtras.songId: ?songId,
    },
  );
}
