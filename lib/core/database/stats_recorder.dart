import '../audio/listening_tracker.dart';
import 'song_repository.dart';

/// Persists listening time and qualified plays reported by the audio engine's
/// [ListeningTracker].
class DbStatsRecorder implements ListeningStatsRecorder {
  DbStatsRecorder(this._songs, {required int initialLifetimeMs})
    : _lifetimeMs = initialLifetimeMs;

  final SongRepository _songs;
  int _lifetimeMs;

  /// Called after every successful write so the UI can refresh.
  void Function()? onChanged;

  /// Persisted lifetime listening time (kept in memory for the live counter).
  Duration get lifetime => Duration(milliseconds: _lifetimeMs);

  @override
  Future<void> addListeningTime(String mediaId, Duration listened) async {
    final ms = listened.inMilliseconds;
    if (ms <= 0) return;
    _lifetimeMs += ms;
    try {
      await _songs.addListeningTime(mediaId, ms, DateTime.now());
    } catch (_) {
      _lifetimeMs -= ms;
      rethrow;
    }
    onChanged?.call();
  }

  @override
  Future<void> recordQualifiedPlay(String mediaId) async {
    await _songs.recordPlay(mediaId, DateTime.now());
    onChanged?.call();
  }

  void resetLifetime() => _lifetimeMs = 0;

  /// Re-reads the lifetime total, e.g. after restoring a backup.
  Future<void> reloadLifetime() async {
    _lifetimeMs = await _songs.lifetimeListenedMs();
    onChanged?.call();
  }
}
