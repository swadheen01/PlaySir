import 'dart:convert';

import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';

import 'app_database.dart';

/// Thrown when a file is not a PlaySir backup.
class BackupFormatException implements Exception {
  const BackupFormatException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// What a restore brought back.
class RestoreSummary {
  const RestoreSummary({
    required this.songsMatched,
    required this.songsMissing,
    required this.playlists,
    required this.historyAdded,
    required this.settingsRestored,
  });

  final int songsMatched;
  final int songsMissing;
  final int playlists;
  final int historyAdded;
  final int settingsRestored;
}

/// Exports playlists, favourites, listening stats, history and settings to
/// one JSON file, and merges such a file back in.
///
/// Restoring is a merge, so it is safe to repeat: counts and totals keep the
/// higher value, history skips plays it already has and playlists with the
/// same name gain the missing songs.
class BackupService {
  BackupService(AppDatabase database, this._prefs) : _db = database.db;

  static const int formatVersion = 1;
  static const String _app = 'PlaySir';

  /// Preferences worth carrying over: app settings and the equalizer.
  static bool _isPortablePref(String key) =>
      key.startsWith('settings.') || key.startsWith('eq.');

  final Database _db;
  final SharedPreferences _prefs;

  // ---------------------------------------------------------------------------
  // Export
  // ---------------------------------------------------------------------------

  Future<String> exportJson() async {
    final songs = await _db.query(
      'songs',
      columns: [
        'id',
        'path',
        'title',
        'artist',
        'is_favorite',
        'favorited_at',
        'play_count',
        'listened_ms',
        'last_played',
      ],
    );
    final pathById = {
      for (final s in songs) s['id']! as int: s['path']! as String,
    };

    final playlists = await _db.query(
      'playlists',
      orderBy: 'name COLLATE NOCASE',
    );
    final entries = await _db.query(
      'playlist_songs',
      orderBy: 'playlist_id, position',
    );
    final playlistSongs = <int, List<String>>{};
    for (final e in entries) {
      final path = pathById[e['song_id']! as int];
      if (path != null) {
        (playlistSongs[e['playlist_id']! as int] ??= []).add(path);
      }
    }

    final settings = <String, Object?>{};
    for (final key in _prefs.getKeys().where(_isPortablePref)) {
      final value = _prefs.get(key);
      settings[key] = switch (value) {
        bool v => {'t': 'b', 'v': v},
        int v => {'t': 'i', 'v': v},
        double v => {'t': 'd', 'v': v},
        String v => {'t': 's', 'v': v},
        List v => {'t': 'l', 'v': v.map((e) => '$e').toList()},
        _ => null,
      };
    }
    settings.removeWhere((_, v) => v == null);

    final data = {
      'app': _app,
      'format': formatVersion,
      'createdAt': DateTime.now().toIso8601String(),
      'settings': settings,
      'songs': [
        for (final s in songs)
          if ((s['is_favorite'] as int? ?? 0) != 0 ||
              (s['play_count'] as int? ?? 0) > 0 ||
              (s['listened_ms'] as int? ?? 0) > 0)
            {
              'path': s['path'],
              'title': s['title'],
              'artist': s['artist'],
              'favorite': (s['is_favorite'] as int? ?? 0) != 0,
              'favoritedAt': s['favorited_at'],
              'playCount': s['play_count'],
              'listenedMs': s['listened_ms'],
              'lastPlayed': s['last_played'],
            },
      ],
      'playlists': [
        for (final pl in playlists)
          {
            'name': pl['name'],
            'createdAt': pl['created_at'],
            'songs': playlistSongs[pl['id']! as int] ?? const <String>[],
          },
      ],
      'stats': {
        for (final r in await _db.query('stats'))
          r['key']! as String: r['value'],
      },
      'daily': {
        for (final r in await _db.query('daily_listening'))
          r['day']! as String: r['listened_ms'],
      },
      'hourly': [
        for (final r in await _db.query('hourly_listening'))
          [r['weekday'], r['hour'], r['listened_ms']],
      ],
      'history': [
        for (final r in await _db.query('play_history', orderBy: 'played_at'))
          [r['path'], r['title'], r['artist'], r['album'], r['played_at']],
      ],
    };
    return const JsonEncoder.withIndent(' ').convert(data);
  }

  // ---------------------------------------------------------------------------
  // Restore
  // ---------------------------------------------------------------------------

  /// Checks [json] and reports what it holds without changing anything.
  static Map<String, Object?> parse(String json) {
    final Object? decoded;
    try {
      decoded = jsonDecode(json);
    } on FormatException {
      throw const BackupFormatException('This file is not a PlaySir backup.');
    }
    if (decoded is! Map<String, Object?> || decoded['app'] != _app) {
      throw const BackupFormatException('This file is not a PlaySir backup.');
    }
    final format = decoded['format'];
    if (format is! int || format > formatVersion) {
      throw const BackupFormatException(
        'This backup was made by a newer PlaySir. Update the app first.',
      );
    }
    return decoded;
  }

  Future<RestoreSummary> restore(Map<String, Object?> data) async {
    final songsData =
        (data['songs'] as List?)?.cast<Map<String, Object?>>() ?? const [];
    final playlistsData =
        (data['playlists'] as List?)?.cast<Map<String, Object?>>() ?? const [];

    // Library lookup: exact path first, then a file name that only one song has
    // (the same music on a new phone may sit in a different folder).
    final library = await _db.query('songs', columns: ['id', 'path']);
    final idByPath = {
      for (final s in library) s['path']! as String: s['id']! as int,
    };
    final idByName = <String, int?>{};
    for (final s in library) {
      final name = p.basename(s['path']! as String).toLowerCase();
      idByName[name] = idByName.containsKey(name) ? null : s['id']! as int;
    }
    final pathById = {for (final e in idByPath.entries) e.value: e.key};
    int? resolve(Object? path) {
      if (path is! String) return null;
      return idByPath[path] ?? idByName[p.basename(path).toLowerCase()];
    }

    var matched = 0, missing = 0, historyAdded = 0;
    await _db.transaction((txn) async {
      // Per-song stats and favourites.
      for (final s in songsData) {
        final id = resolve(s['path']);
        if (id == null) {
          missing++;
          continue;
        }
        matched++;
        await txn.rawUpdate(
          '''
          UPDATE songs SET
            play_count = MAX(play_count, ?),
            listened_ms = MAX(listened_ms, ?),
            last_played = CASE WHEN last_played IS NULL OR last_played < ?
                               THEN ? ELSE last_played END,
            is_favorite = CASE WHEN ? = 1 THEN 1 ELSE is_favorite END,
            favorited_at = COALESCE(favorited_at, ?)
          WHERE id = ?''',
          [
            _int(s['playCount']),
            _int(s['listenedMs']),
            _int(s['lastPlayed']),
            s['lastPlayed'],
            s['favorite'] == true ? 1 : 0,
            s['favorite'] == true ? s['favoritedAt'] : null,
            id,
          ],
        );
      }

      // Playlists, merged by name.
      final existing = await txn.query('playlists', columns: ['id', 'name']);
      final playlistByName = {
        for (final r in existing)
          (r['name']! as String).toLowerCase(): r['id']! as int,
      };
      final now = DateTime.now().millisecondsSinceEpoch;
      for (final pl in playlistsData) {
        final name = (pl['name'] as String?)?.trim() ?? '';
        if (name.isEmpty) continue;
        final id =
            playlistByName[name.toLowerCase()] ??
            await txn.insert('playlists', {
              'name': name,
              'created_at': _int(pl['createdAt'], fallback: now),
              'updated_at': now,
            });
        playlistByName[name.toLowerCase()] = id;
        final current = await txn.query(
          'playlist_songs',
          columns: ['song_id', 'position'],
          where: 'playlist_id = ?',
          whereArgs: [id],
        );
        final inPlaylist = {for (final r in current) r['song_id']! as int};
        var position =
            current.fold<int>(
              -1,
              (m, r) => (r['position']! as int) > m ? r['position']! as int : m,
            ) +
            1;
        for (final path in (pl['songs'] as List?) ?? const []) {
          final songId = resolve(path);
          if (songId == null || !inPlaylist.add(songId)) continue;
          await txn.insert('playlist_songs', {
            'playlist_id': id,
            'song_id': songId,
            'position': position++,
          });
        }
      }

      // Totals: keep the larger value.
      final stats = (data['stats'] as Map?) ?? const {};
      for (final e in stats.entries) {
        await txn.rawInsert(
          'INSERT OR IGNORE INTO stats(key, value) VALUES(?, 0)',
          ['${e.key}'],
        );
        await txn.rawUpdate(
          'UPDATE stats SET value = MAX(value, ?) WHERE key = ?',
          [_int(e.value), '${e.key}'],
        );
      }
      final daily = (data['daily'] as Map?) ?? const {};
      for (final e in daily.entries) {
        await txn.rawInsert(
          'INSERT OR IGNORE INTO daily_listening(day, listened_ms) VALUES(?, 0)',
          ['${e.key}'],
        );
        await txn.rawUpdate(
          'UPDATE daily_listening SET listened_ms = MAX(listened_ms, ?) WHERE day = ?',
          [_int(e.value), '${e.key}'],
        );
      }
      for (final row in (data['hourly'] as List?) ?? const []) {
        if (row is! List || row.length < 3) continue;
        await txn.rawInsert(
          'INSERT OR IGNORE INTO hourly_listening(weekday, hour, listened_ms) '
          'VALUES(?, ?, 0)',
          [_int(row[0]), _int(row[1])],
        );
        await txn.rawUpdate(
          'UPDATE hourly_listening SET listened_ms = MAX(listened_ms, ?) '
          'WHERE weekday = ? AND hour = ?',
          [_int(row[2]), _int(row[0]), _int(row[1])],
        );
      }

      // History: add plays that aren't there yet. Paths are mapped to this
      // device's file when the song was found under another folder.
      final seen = <String>{
        for (final r in await txn.query(
          'play_history',
          columns: ['path', 'played_at'],
        ))
          '${r['path']}|${r['played_at']}',
      };
      final batch = txn.batch();
      for (final row in (data['history'] as List?) ?? const []) {
        if (row is! List ||
            row.length < 5 ||
            row[0] is! String ||
            row[1] is! String) {
          continue;
        }
        final songId = resolve(row[0]);
        final path = songId == null ? row[0] as String : pathById[songId]!;
        final playedAt = _int(row[4]);
        if (playedAt <= 0 || !seen.add('$path|$playedAt')) continue;
        batch.insert('play_history', {
          'path': path,
          'title': row[1],
          'artist': row[2] is String ? row[2] : null,
          'album': row[3] is String ? row[3] : null,
          'played_at': playedAt,
        });
        historyAdded++;
      }
      await batch.commit(noResult: true);
    });

    // Settings and equalizer.
    var settingsRestored = 0;
    final settings = (data['settings'] as Map?) ?? const {};
    for (final e in settings.entries) {
      final key = '${e.key}';
      final entry = e.value;
      if (!_isPortablePref(key) || entry is! Map) continue;
      final v = entry['v'];
      final ok = switch ((entry['t'], v)) {
        ('b', bool b) => await _prefs.setBool(key, b),
        ('i', int i) => await _prefs.setInt(key, i),
        ('d', num d) => await _prefs.setDouble(key, d.toDouble()),
        ('s', String s) => await _prefs.setString(key, s),
        ('l', List l) => await _prefs.setStringList(
          key,
          l.map((x) => '$x').toList(),
        ),
        _ => false,
      };
      if (ok) settingsRestored++;
    }

    return RestoreSummary(
      songsMatched: matched,
      songsMissing: missing,
      playlists: playlistsData.length,
      historyAdded: historyAdded,
      settingsRestored: settingsRestored,
    );
  }

  static int _int(Object? v, {int fallback = 0}) => switch (v) {
    int i => i,
    num n => n.toInt(),
    String s => int.tryParse(s) ?? fallback,
    _ => fallback,
  };

  /// "PlaySir-backup-2026-12-15.json".
  static String fileName([DateTime? at]) {
    final t = at ?? DateTime.now();
    String two(int n) => n.toString().padLeft(2, '0');
    return 'PlaySir-backup-${t.year}-${two(t.month)}-${two(t.day)}.json';
  }
}
