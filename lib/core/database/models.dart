import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import '../audio/media_item_x.dart';

/// A scanned audio file plus its listening statistics.
@immutable
class Song {
  Song({
    required this.id,
    required this.path,
    required this.title,
    required this.durationMs,
    required this.folder,
    required this.dateAdded,
    this.artist,
    this.album,
    this.albumArtist,
    this.genre,
    this.trackNumber,
    this.discNumber,
    this.year,
    this.artPath,
    this.playCount = 0,
    this.listenedMs = 0,
    this.lastPlayed,
    this.fileSize = 0,
  }) : searchKey = '$title ${artist ?? ''} ${album ?? ''}'.toLowerCase();

  factory Song.fromRow(Map<String, Object?> row) => Song(
    id: row['id']! as int,
    path: row['path']! as String,
    title: row['title']! as String,
    artist: row['artist'] as String?,
    album: row['album'] as String?,
    albumArtist: row['album_artist'] as String?,
    genre: row['genre'] as String?,
    trackNumber: row['track_number'] as int?,
    discNumber: row['disc_number'] as int?,
    year: row['year'] as int?,
    durationMs: row['duration_ms'] as int? ?? 0,
    folder: row['folder']! as String,
    artPath: row['art_path'] as String?,
    dateAdded: DateTime.fromMillisecondsSinceEpoch(row['date_added']! as int),
    playCount: row['play_count'] as int? ?? 0,
    listenedMs: row['listened_ms'] as int? ?? 0,
    lastPlayed: row['last_played'] == null
        ? null
        : DateTime.fromMillisecondsSinceEpoch(row['last_played']! as int),
    fileSize: row['file_size'] as int? ?? 0,
  );

  final int id;
  final String path;
  final String title;
  final String? artist;
  final String? album;
  final String? albumArtist;
  final String? genre;
  final int? trackNumber;
  final int? discNumber;
  final int? year;
  final int durationMs;
  final String folder;
  final String? artPath;
  final DateTime dateAdded;
  final int playCount;
  final int listenedMs;
  final DateTime? lastPlayed;

  /// File size in bytes (0 when unknown).
  final int fileSize;

  /// Lower-cased "title artist album" used by instant search.
  final String searchKey;

  static const String unknownArtist = 'Unknown artist';
  static const String unknownAlbum = 'Unknown album';

  Duration get duration => Duration(milliseconds: durationMs);
  String get displayArtist =>
      (artist?.trim().isNotEmpty ?? false) ? artist!.trim() : unknownArtist;
  String get displayAlbum =>
      (album?.trim().isNotEmpty ?? false) ? album!.trim() : unknownAlbum;
  String get displayAlbumArtist => (albumArtist?.trim().isNotEmpty ?? false)
      ? albumArtist!.trim()
      : displayArtist;
  String get folderName => p.basename(folder);
  String get extension => p.extension(path).replaceFirst('.', '').toUpperCase();

  MediaItem toMediaItem() => buildMediaItem(
    filePath: path,
    title: title,
    songId: id,
    artist: displayArtist,
    album: displayAlbum,
    genre: genre,
    duration: durationMs > 0 ? duration : null,
    artUri: artPath == null ? null : Uri.file(artPath!),
  );

  bool get artExists => artPath != null && File(artPath!).existsSync();

  @override
  bool operator ==(Object other) =>
      other is Song &&
      other.id == id &&
      other.playCount == playCount &&
      other.listenedMs == listenedMs &&
      other.artPath == artPath &&
      other.title == title;

  @override
  int get hashCode => Object.hash(id, playCount, listenedMs, artPath, title);
}

@immutable
class Playlist {
  const Playlist({
    required this.id,
    required this.name,
    required this.songCount,
    required this.createdAt,
    this.artPath,
  });

  factory Playlist.fromRow(Map<String, Object?> row) => Playlist(
    id: row['id']! as int,
    name: row['name']! as String,
    songCount: row['song_count'] as int? ?? 0,
    createdAt: DateTime.fromMillisecondsSinceEpoch(row['created_at']! as int),
    artPath: row['art_path'] as String?,
  );

  final int id;
  final String name;
  final int songCount;
  final DateTime createdAt;
  final String? artPath;
}

/// Songs grouped by album (album title + album artist).
@immutable
class Album {
  const Album({
    required this.key,
    required this.title,
    required this.artist,
    required this.songs,
    this.artPath,
    this.year,
  });

  final String key;
  final String title;
  final String artist;
  final List<Song> songs;
  final String? artPath;
  final int? year;

  Duration get duration =>
      songs.fold(Duration.zero, (total, s) => total + s.duration);
}

@immutable
class Artist {
  const Artist({
    required this.name,
    required this.songs,
    required this.albumCount,
    this.artPath,
  });

  final String name;
  final List<Song> songs;
  final int albumCount;
  final String? artPath;
}

@immutable
class MusicFolder {
  const MusicFolder({required this.path, required this.songs});

  final String path;
  final List<Song> songs;

  String get name => p.basename(path);
  String get parent => p.dirname(path);
}

@immutable
class TopArtist {
  const TopArtist({
    required this.name,
    required this.plays,
    required this.listened,
    this.artPath,
  });

  final String name;
  final int plays;
  final Duration listened;
  final String? artPath;
}

/// One counted play in the listening history.
@immutable
class HistoryEntry {
  const HistoryEntry({
    required this.id,
    required this.path,
    required this.title,
    required this.playedAt,
    this.artist,
    this.album,
    this.songId,
    this.artPath,
  });

  factory HistoryEntry.fromRow(Map<String, Object?> row) => HistoryEntry(
    id: row['id']! as int,
    path: row['path']! as String,
    title: row['title']! as String,
    artist: row['artist'] as String?,
    album: row['album'] as String?,
    playedAt: DateTime.fromMillisecondsSinceEpoch(row['played_at']! as int),
    songId: row['song_id'] as int?,
    artPath: row['art_path'] as String?,
  );

  final int id;
  final String path;
  final String title;
  final String? artist;
  final String? album;
  final DateTime playedAt;

  /// Null when the file is no longer in the library.
  final int? songId;
  final String? artPath;

  String get displayArtist => (artist?.trim().isNotEmpty ?? false)
      ? artist!.trim()
      : Song.unknownArtist;
}

/// A ranked song or artist in the yearly recap.
@immutable
class RecapItem {
  const RecapItem({
    required this.name,
    required this.plays,
    this.detail,
    this.artPath,
    this.songId,
  });

  final String name;
  final String? detail;
  final int plays;
  final String? artPath;
  final int? songId;
}

/// A year of listening, for the "Your year in music" recap.
@immutable
class YearRecap {
  const YearRecap({
    required this.year,
    required this.listened,
    required this.plays,
    required this.distinctSongs,
    required this.activeDays,
    required this.longestStreak,
    required this.monthly,
    required this.topSongs,
    required this.topArtists,
  });

  final int year;
  final Duration listened;
  final int plays;
  final int distinctSongs;
  final int activeDays;
  final int longestStreak;

  /// Listening per month, January first.
  final List<Duration> monthly;
  final List<RecapItem> topSongs;
  final List<RecapItem> topArtists;

  bool get isEmpty => listened == Duration.zero && plays == 0;

  /// Index (0 = January) of the month with the most listening.
  int get topMonth {
    var best = 0;
    for (var i = 1; i < monthly.length; i++) {
      if (monthly[i] > monthly[best]) best = i;
    }
    return best;
  }
}

@immutable
class ListeningSummary {
  const ListeningSummary({
    required this.lifetime,
    required this.today,
    required this.thisWeek,
    required this.streakDays,
    required this.totalPlays,
    required this.songsPlayed,
  });

  static const ListeningSummary empty = ListeningSummary(
    lifetime: Duration.zero,
    today: Duration.zero,
    thisWeek: Duration.zero,
    streakDays: 0,
    totalPlays: 0,
    songsPlayed: 0,
  );

  final Duration lifetime;
  final Duration today;
  final Duration thisWeek;
  final int streakDays;
  final int totalPlays;
  final int songsPlayed;
}
