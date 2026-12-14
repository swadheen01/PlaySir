import 'package:sqflite/sqflite.dart';

import 'app_database.dart';
import 'models.dart';

/// File facts used to decide whether a file must be re-parsed on rescan.
typedef IndexedFile = ({int id, int modified, int size});

/// Metadata produced by the scanner for one file.
typedef ScannedTrack = Map<String, Object?>;

class SongRepository {
  SongRepository(AppDatabase database) : _db = database.db;

  final Database _db;

  static const String lifetimeKey = 'lifetime_listened_ms';

  // ---------------------------------------------------------------------------
  // Library
  // ---------------------------------------------------------------------------

  Future<List<Song>> allSongs() async {
    final rows = await _db.query('songs', orderBy: 'title COLLATE NOCASE');
    return rows.map(Song.fromRow).toList(growable: false);
  }

  Future<Map<String, IndexedFile>> scanIndex() async {
    final rows = await _db.query(
      'songs',
      columns: ['id', 'path', 'file_modified', 'file_size'],
    );
    return {
      for (final r in rows)
        r['path']! as String: (
          id: r['id']! as int,
          modified: r['file_modified']! as int,
          size: r['file_size']! as int,
        ),
    };
  }

  /// Applies one scan pass atomically: new rows, changed rows, vanished rows.
  /// Statistics columns (plays, favorites, listening time) are never touched
  /// for files that still exist.
  Future<void> applyScan({
    required List<ScannedTrack> inserts,
    required Map<int, ScannedTrack> updates,
    required List<int> deleteIds,
  }) async {
    await _db.transaction((txn) async {
      final batch = txn.batch();
      final now = DateTime.now().millisecondsSinceEpoch;
      for (final track in inserts) {
        batch.insert('songs', {
          ...track,
          'date_added': now,
        }, conflictAlgorithm: ConflictAlgorithm.ignore);
      }
      updates.forEach((id, track) {
        batch.update('songs', track, where: 'id = ?', whereArgs: [id]);
      });
      for (var i = 0; i < deleteIds.length; i += 500) {
        final chunk = deleteIds.sublist(
          i,
          i + 500 > deleteIds.length ? deleteIds.length : i + 500,
        );
        batch.delete(
          'songs',
          where: 'id IN (${List.filled(chunk.length, '?').join(',')})',
          whereArgs: chunk,
        );
      }
      await batch.commit(noResult: true);
    });
  }

  Future<List<Song>> songsByPaths(List<String> paths) async {
    if (paths.isEmpty) return const [];
    final result = <Song>[];
    for (var i = 0; i < paths.length; i += 500) {
      final chunk = paths.sublist(
        i,
        i + 500 > paths.length ? paths.length : i + 500,
      );
      final rows = await _db.query(
        'songs',
        where: 'path IN (${List.filled(chunk.length, '?').join(',')})',
        whereArgs: chunk,
      );
      result.addAll(rows.map(Song.fromRow));
    }
    return result;
  }

  // ---------------------------------------------------------------------------
  // Favorites
  // ---------------------------------------------------------------------------

  Future<Set<int>> favoriteIds() async {
    final rows = await _db.query(
      'songs',
      columns: ['id'],
      where: 'is_favorite = 1',
    );
    return {for (final r in rows) r['id']! as int};
  }

  Future<void> setFavorite(int songId, bool favorite) => _db.update(
    'songs',
    {
      'is_favorite': favorite ? 1 : 0,
      'favorited_at': favorite ? DateTime.now().millisecondsSinceEpoch : null,
    },
    where: 'id = ?',
    whereArgs: [songId],
  );

  Future<List<Song>> favorites() async {
    final rows = await _db.query(
      'songs',
      where: 'is_favorite = 1',
      orderBy: 'favorited_at DESC',
    );
    return rows.map(Song.fromRow).toList(growable: false);
  }

  // ---------------------------------------------------------------------------
  // Smart lists
  // ---------------------------------------------------------------------------

  Future<List<Song>> mostPlayed({int limit = 100}) async {
    final rows = await _db.query(
      'songs',
      where: 'play_count > 0',
      orderBy: 'play_count DESC, listened_ms DESC',
      limit: limit,
    );
    return rows.map(Song.fromRow).toList(growable: false);
  }

  Future<List<Song>> recentlyAdded({int limit = 100}) async {
    final rows = await _db.query(
      'songs',
      orderBy: 'date_added DESC, title',
      limit: limit,
    );
    return rows.map(Song.fromRow).toList(growable: false);
  }

  Future<List<Song>> recentlyPlayed({int limit = 100}) async {
    final rows = await _db.query(
      'songs',
      where: 'last_played IS NOT NULL',
      orderBy: 'last_played DESC',
      limit: limit,
    );
    return rows.map(Song.fromRow).toList(growable: false);
  }

  // ---------------------------------------------------------------------------
  // Statistics
  // ---------------------------------------------------------------------------

  Future<int> lifetimeListenedMs() async {
    final rows = await _db.query(
      'stats',
      columns: ['value'],
      where: 'key = ?',
      whereArgs: [lifetimeKey],
    );
    return rows.isEmpty ? 0 : rows.first['value']! as int;
  }

  /// Adds listening time to the song, the lifetime total and today's bucket.
  Future<void> addListeningTime(String path, int ms, DateTime when) async {
    final day = dayKey(when);
    await _db.transaction((txn) async {
      await txn.rawUpdate(
        'UPDATE songs SET listened_ms = listened_ms + ? WHERE path = ?',
        [ms, path],
      );
      await txn.rawInsert(
        'INSERT OR IGNORE INTO stats(key, value) VALUES(?, 0)',
        [lifetimeKey],
      );
      await txn.rawUpdate('UPDATE stats SET value = value + ? WHERE key = ?', [
        ms,
        lifetimeKey,
      ]);
      await txn.rawInsert(
        'INSERT OR IGNORE INTO daily_listening(day, listened_ms) VALUES(?, 0)',
        [day],
      );
      await txn.rawUpdate(
        'UPDATE daily_listening SET listened_ms = listened_ms + ? WHERE day = ?',
        [ms, day],
      );
      // Hour-of-week bucket for the listening heatmap (Monday = 1).
      await txn.rawInsert(
        'INSERT OR IGNORE INTO hourly_listening(weekday, hour, listened_ms) '
        'VALUES(?, ?, 0)',
        [when.weekday, when.hour],
      );
      await txn.rawUpdate(
        'UPDATE hourly_listening SET listened_ms = listened_ms + ? '
        'WHERE weekday = ? AND hour = ?',
        [ms, when.weekday, when.hour],
      );
    });
  }

  /// Counts one play and adds it to the listening history.
  Future<void> recordPlay(String path, DateTime when) async {
    final at = when.millisecondsSinceEpoch;
    await _db.transaction((txn) async {
      await txn.rawUpdate(
        'UPDATE songs SET play_count = play_count + 1, last_played = ? '
        'WHERE path = ?',
        [at, path],
      );
      await txn.rawInsert(
        'INSERT INTO play_history(path, title, artist, album, played_at) '
        'SELECT path, title, artist, album, ? FROM songs WHERE path = ?',
        [at, path],
      );
    });
  }

  // ---------------------------------------------------------------------------
  // History, charts and recap
  // ---------------------------------------------------------------------------

  Future<List<HistoryEntry>> history({int limit = 300, int offset = 0}) async {
    final rows = await _db.rawQuery(
      '''
      SELECT h.id, h.path, h.title, h.artist, h.album, h.played_at,
             s.id AS song_id, s.art_path
      FROM play_history h
      LEFT JOIN songs s ON s.path = h.path
      ORDER BY h.played_at DESC
      LIMIT ? OFFSET ?''',
      [limit, offset],
    );
    return rows.map(HistoryEntry.fromRow).toList(growable: false);
  }

  Future<void> removeHistoryEntry(int id) =>
      _db.delete('play_history', where: 'id = ?', whereArgs: [id]);

  Future<void> clearHistory() => _db.delete('play_history');

  /// Listening per weekday (1 = Monday) and hour, all time.
  Future<Map<(int, int), Duration>> hourlyListening() async {
    final rows = await _db.query('hourly_listening');
    return {
      for (final r in rows)
        (r['weekday']! as int, r['hour']! as int): Duration(
          milliseconds: r['listened_ms']! as int,
        ),
    };
  }

  /// Daily listening between [from] and [to] (inclusive), keyed by [dayKey].
  Future<Map<String, Duration>> dailyListening(
    DateTime from,
    DateTime to,
  ) async {
    final rows = await _db.query(
      'daily_listening',
      where: 'day >= ? AND day <= ?',
      whereArgs: [dayKey(from), dayKey(to)],
    );
    return {
      for (final r in rows)
        r['day']! as String: Duration(milliseconds: r['listened_ms']! as int),
    };
  }

  /// Years that have any listening or history, newest first.
  Future<List<int>> recapYears() async {
    final rows = await _db.rawQuery('''
      SELECT DISTINCT substr(day, 1, 4) AS y FROM daily_listening
      UNION
      SELECT DISTINCT strftime('%Y', played_at / 1000, 'unixepoch', 'localtime')
        FROM play_history
      ORDER BY y DESC''');
    return rows
        .map((r) => int.tryParse('${r['y']}'))
        .whereType<int>()
        .toList(growable: false);
  }

  Future<YearRecap> recap(int year) async {
    final start = DateTime(year).millisecondsSinceEpoch;
    final end = DateTime(year + 1).millisecondsSinceEpoch;

    final days = await _db.query(
      'daily_listening',
      where: 'day >= ? AND day < ?',
      whereArgs: ['$year-01-01', '${year + 1}-01-01'],
      orderBy: 'day',
    );
    var totalMs = 0;
    final monthMs = List<int>.filled(12, 0);
    var longestStreak = 0, streak = 0;
    DateTime? previous;
    for (final r in days) {
      final ms = r['listened_ms']! as int;
      if (ms <= 0) continue;
      final day = DateTime.parse(r['day']! as String);
      totalMs += ms;
      monthMs[day.month - 1] += ms;
      final consecutive =
          previous != null &&
          DateTime(previous.year, previous.month, previous.day + 1) == day;
      streak = consecutive ? streak + 1 : 1;
      if (streak > longestStreak) longestStreak = streak;
      previous = day;
    }
    final activeDays = days.where((r) => (r['listened_ms']! as int) > 0).length;

    final topSongRows = await _db.rawQuery(
      '''
      SELECT h.path, h.title, h.artist, COUNT(*) AS plays, s.art_path, s.id AS song_id
      FROM play_history h LEFT JOIN songs s ON s.path = h.path
      WHERE h.played_at >= ? AND h.played_at < ?
      GROUP BY h.path ORDER BY plays DESC LIMIT 5''',
      [start, end],
    );
    final topArtistRows = await _db.rawQuery(
      '''
      SELECT COALESCE(NULLIF(TRIM(h.artist), ''), ?) AS name, COUNT(*) AS plays,
             MAX(s.art_path) AS art_path
      FROM play_history h LEFT JOIN songs s ON s.path = h.path
      WHERE h.played_at >= ? AND h.played_at < ?
      GROUP BY name ORDER BY plays DESC LIMIT 5''',
      [Song.unknownArtist, start, end],
    );
    final counts = await _db.rawQuery(
      '''
      SELECT COUNT(*) AS plays, COUNT(DISTINCT path) AS songs
      FROM play_history WHERE played_at >= ? AND played_at < ?''',
      [start, end],
    );

    return YearRecap(
      year: year,
      listened: Duration(milliseconds: totalMs),
      plays: (counts.first['plays'] as int?) ?? 0,
      distinctSongs: (counts.first['songs'] as int?) ?? 0,
      activeDays: activeDays,
      longestStreak: longestStreak,
      monthly: [for (final ms in monthMs) Duration(milliseconds: ms)],
      topSongs: [
        for (final r in topSongRows)
          RecapItem(
            name: r['title']! as String,
            detail: (r['artist'] as String?)?.trim().isNotEmpty ?? false
                ? r['artist']! as String
                : Song.unknownArtist,
            plays: r['plays']! as int,
            artPath: r['art_path'] as String?,
            songId: r['song_id'] as int?,
          ),
      ],
      topArtists: [
        for (final r in topArtistRows)
          RecapItem(
            name: r['name']! as String,
            plays: r['plays']! as int,
            artPath: r['art_path'] as String?,
          ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // Editing
  // ---------------------------------------------------------------------------

  /// Saves edited tags (and the file's new size / time when it was rewritten,
  /// so the next scan doesn't treat it as changed).
  Future<void> updateTags(int songId, Map<String, Object?> values) =>
      _db.update('songs', values, where: 'id = ?', whereArgs: [songId]);

  /// Removes songs from the library (after their files were deleted).
  Future<void> deleteSongs(List<int> ids) async {
    if (ids.isEmpty) return;
    await _db.delete(
      'songs',
      where: 'id IN (${List.filled(ids.length, '?').join(',')})',
      whereArgs: ids,
    );
  }

  Future<List<TopArtist>> topArtists({int limit = 5}) async {
    final rows = await _db.rawQuery(
      '''
      SELECT COALESCE(NULLIF(TRIM(artist), ''), ?) AS name,
             SUM(play_count) AS plays,
             SUM(listened_ms) AS listened,
             MAX(art_path) AS art
      FROM songs
      WHERE play_count > 0 OR listened_ms > 0
      GROUP BY name
      ORDER BY plays DESC, listened DESC
      LIMIT ?''',
      [Song.unknownArtist, limit],
    );
    return rows
        .map(
          (r) => TopArtist(
            name: r['name']! as String,
            plays: (r['plays'] as int?) ?? 0,
            listened: Duration(milliseconds: (r['listened'] as int?) ?? 0),
            artPath: r['art'] as String?,
          ),
        )
        .toList(growable: false);
  }

  Future<ListeningSummary> summary() async {
    final now = DateTime.now();
    final lifetime = await lifetimeListenedMs();
    final days = await _db.query(
      'daily_listening',
      where: 'day >= ?',
      whereArgs: [dayKey(now.subtract(const Duration(days: 400)))],
      orderBy: 'day DESC',
    );
    final byDay = {
      for (final r in days) r['day']! as String: r['listened_ms']! as int,
    };

    final today = byDay[dayKey(now)] ?? 0;
    var week = 0;
    for (var i = 0; i < 7; i++) {
      week += byDay[dayKey(now.subtract(Duration(days: i)))] ?? 0;
    }
    // Streak: consecutive days with listening, ending today (or yesterday if
    // nothing has been played yet today).
    var streak = 0;
    var cursor = now;
    if ((byDay[dayKey(cursor)] ?? 0) == 0) {
      cursor = cursor.subtract(const Duration(days: 1));
    }
    while ((byDay[dayKey(cursor)] ?? 0) > 0) {
      streak++;
      cursor = cursor.subtract(const Duration(days: 1));
    }

    final totals = await _db.rawQuery(
      'SELECT SUM(play_count) AS plays, '
      'SUM(CASE WHEN play_count > 0 THEN 1 ELSE 0 END) AS played FROM songs',
    );
    return ListeningSummary(
      lifetime: Duration(milliseconds: lifetime),
      today: Duration(milliseconds: today),
      thisWeek: Duration(milliseconds: week),
      streakDays: streak,
      totalPlays: (totals.first['plays'] as int?) ?? 0,
      songsPlayed: (totals.first['played'] as int?) ?? 0,
    );
  }

  Future<void> resetStatistics() async {
    await _db.transaction((txn) async {
      await txn.rawUpdate(
        'UPDATE songs SET play_count = 0, listened_ms = 0, last_played = NULL',
      );
      await txn.delete('stats');
      await txn.delete('daily_listening');
      await txn.delete('hourly_listening');
      await txn.delete('play_history');
    });
  }

  static String dayKey(DateTime t) =>
      '${t.year.toString().padLeft(4, '0')}-'
      '${t.month.toString().padLeft(2, '0')}-'
      '${t.day.toString().padLeft(2, '0')}';
}
