import 'package:sqflite/sqflite.dart';

import 'app_database.dart';
import 'models.dart';

class PlaylistRepository {
  PlaylistRepository(AppDatabase database) : _db = database.db;

  final Database _db;

  Future<List<Playlist>> playlists() async {
    final rows = await _db.rawQuery('''
      SELECT p.id, p.name, p.created_at,
             (SELECT COUNT(*) FROM playlist_songs ps WHERE ps.playlist_id = p.id)
               AS song_count,
             (SELECT s.art_path FROM playlist_songs ps
                JOIN songs s ON s.id = ps.song_id
                WHERE ps.playlist_id = p.id AND s.art_path IS NOT NULL
                ORDER BY ps.position LIMIT 1) AS art_path
      FROM playlists p
      ORDER BY p.name COLLATE NOCASE''');
    return rows.map(Playlist.fromRow).toList(growable: false);
  }

  Future<Playlist?> playlist(int id) async {
    final all = await playlists();
    for (final p in all) {
      if (p.id == id) return p;
    }
    return null;
  }

  Future<int> create(String name) {
    final now = DateTime.now().millisecondsSinceEpoch;
    return _db.insert('playlists', {
      'name': name.trim(),
      'created_at': now,
      'updated_at': now,
    });
  }

  Future<void> rename(int id, String name) => _db.update(
    'playlists',
    {'name': name.trim(), 'updated_at': DateTime.now().millisecondsSinceEpoch},
    where: 'id = ?',
    whereArgs: [id],
  );

  Future<void> delete(int id) =>
      _db.delete('playlists', where: 'id = ?', whereArgs: [id]);

  Future<List<Song>> songs(int playlistId) async {
    final rows = await _db.rawQuery(
      '''
      SELECT s.* FROM playlist_songs ps
      JOIN songs s ON s.id = ps.song_id
      WHERE ps.playlist_id = ?
      ORDER BY ps.position''',
      [playlistId],
    );
    return rows.map(Song.fromRow).toList(growable: false);
  }

  /// Appends songs; songs already in the playlist are skipped.
  /// Returns how many were actually added.
  Future<int> addSongs(int playlistId, List<int> songIds) async {
    if (songIds.isEmpty) return 0;
    return _db.transaction((txn) async {
      final maxRow = await txn.rawQuery(
        'SELECT MAX(position) AS m FROM playlist_songs WHERE playlist_id = ?',
        [playlistId],
      );
      var position = ((maxRow.first['m'] as int?) ?? -1) + 1;
      var added = 0;
      for (final id in songIds) {
        final inserted = await txn.insert('playlist_songs', {
          'playlist_id': playlistId,
          'song_id': id,
          'position': position,
        }, conflictAlgorithm: ConflictAlgorithm.ignore);
        if (inserted > 0) {
          added++;
          position++;
        }
      }
      await txn.update(
        'playlists',
        {'updated_at': DateTime.now().millisecondsSinceEpoch},
        where: 'id = ?',
        whereArgs: [playlistId],
      );
      return added;
    });
  }

  Future<void> removeSong(int playlistId, int songId) => _db.delete(
    'playlist_songs',
    where: 'playlist_id = ? AND song_id = ?',
    whereArgs: [playlistId, songId],
  );

  /// Rewrites the order of a playlist to match [orderedSongIds].
  Future<void> reorder(int playlistId, List<int> orderedSongIds) async {
    await _db.transaction((txn) async {
      final batch = txn.batch();
      for (var i = 0; i < orderedSongIds.length; i++) {
        batch.update(
          'playlist_songs',
          {'position': i},
          where: 'playlist_id = ? AND song_id = ?',
          whereArgs: [playlistId, orderedSongIds[i]],
        );
      }
      await batch.commit(noResult: true);
    });
  }
}
