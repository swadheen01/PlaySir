import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

/// Opens the PlaySir SQLite database.
///
/// sqflite needs no code generation, and every query here sticks to SQL that
/// the oldest supported Android system SQLite (API 23, SQLite 3.8) understands:
/// no UPSERT, no window functions.
class AppDatabase {
  AppDatabase._(this.db);

  final Database db;

  static const int _version = 2;

  static Future<AppDatabase> open() async {
    final dir = await getDatabasesPath();
    final db = await openDatabase(
      p.join(dir, 'playsir.db'),
      version: _version,
      onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON'),
      onCreate: (db, version) async {
        await _create(db);
        await _createV2(db);
      },
      onUpgrade: (db, oldVersion, newVersion) async {
        if (oldVersion < 2) await _createV2(db);
      },
    );
    return AppDatabase._(db);
  }

  /// Version 2: listening history and hour-of-week listening totals.
  ///
  /// History rows keep a snapshot of title and artist, so the timeline and
  /// yearly recap still read correctly after a file is removed.
  static Future<void> _createV2(Database db) async {
    final batch = db.batch()
      ..execute('''
        CREATE TABLE IF NOT EXISTS play_history (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          path TEXT NOT NULL,
          title TEXT NOT NULL,
          artist TEXT,
          album TEXT,
          played_at INTEGER NOT NULL
        )''')
      ..execute(
        'CREATE INDEX IF NOT EXISTS idx_history_played_at '
        'ON play_history(played_at)',
      )
      ..execute('''
        CREATE TABLE IF NOT EXISTS hourly_listening (
          weekday INTEGER NOT NULL,
          hour INTEGER NOT NULL,
          listened_ms INTEGER NOT NULL,
          PRIMARY KEY (weekday, hour)
        )''');
    await batch.commit(noResult: true);
  }

  static Future<void> _create(Database db) async {
    final batch = db.batch()
      ..execute('''
        CREATE TABLE songs (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          path TEXT NOT NULL UNIQUE,
          title TEXT NOT NULL,
          artist TEXT,
          album TEXT,
          album_artist TEXT,
          genre TEXT,
          track_number INTEGER,
          disc_number INTEGER,
          year INTEGER,
          duration_ms INTEGER NOT NULL DEFAULT 0,
          folder TEXT NOT NULL,
          art_path TEXT,
          file_modified INTEGER NOT NULL DEFAULT 0,
          file_size INTEGER NOT NULL DEFAULT 0,
          date_added INTEGER NOT NULL,
          is_favorite INTEGER NOT NULL DEFAULT 0,
          favorited_at INTEGER,
          play_count INTEGER NOT NULL DEFAULT 0,
          listened_ms INTEGER NOT NULL DEFAULT 0,
          last_played INTEGER
        )''')
      ..execute('CREATE INDEX idx_songs_favorite ON songs(is_favorite)')
      ..execute('CREATE INDEX idx_songs_play_count ON songs(play_count)')
      ..execute('CREATE INDEX idx_songs_date_added ON songs(date_added)')
      ..execute('''
        CREATE TABLE playlists (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          name TEXT NOT NULL,
          created_at INTEGER NOT NULL,
          updated_at INTEGER NOT NULL
        )''')
      ..execute('''
        CREATE TABLE playlist_songs (
          playlist_id INTEGER NOT NULL REFERENCES playlists(id) ON DELETE CASCADE,
          song_id INTEGER NOT NULL REFERENCES songs(id) ON DELETE CASCADE,
          position INTEGER NOT NULL,
          PRIMARY KEY (playlist_id, song_id)
        )''')
      ..execute(
        'CREATE INDEX idx_playlist_songs_pos ON playlist_songs(playlist_id, position)',
      )
      ..execute('''
        CREATE TABLE stats (
          key TEXT PRIMARY KEY,
          value INTEGER NOT NULL
        )''')
      ..execute('''
        CREATE TABLE daily_listening (
          day TEXT PRIMARY KEY,
          listened_ms INTEGER NOT NULL
        )''');
    await batch.commit(noResult: true);
  }
}
