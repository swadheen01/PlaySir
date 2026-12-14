import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:audio_metadata_reader/audio_metadata_reader.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../core/database/song_repository.dart';

enum LibraryAccess { unknown, granted, denied, permanentlyDenied }

class ScanSummary {
  const ScanSummary({
    required this.total,
    required this.added,
    required this.updated,
    required this.removed,
  });

  final int total;
  final int added;
  final int updated;
  final int removed;
}

typedef ScanProgress = void Function(int done, int total);

/// Finds audio files on device storage and syncs them into the database.
///
/// * Android: walks every storage volume root (internal + SD cards), skipping
///   `Android/`, hidden folders and folders containing `.nomedia`.
/// * iOS: walks the app's Documents folder (files added through the Files app
///   or Finder, enabled by `UIFileSharingEnabled`).
///
/// Directory walking and tag parsing run in background isolates so the UI
/// never stutters. Unchanged files (same size and modification time) are not
/// parsed again, so rescans are fast.
class LibraryScanner {
  LibraryScanner(this._songs);

  final SongRepository _songs;

  static const Set<String> audioExtensions = {
    '.mp3',
    '.flac',
    '.wav',
    '.aac',
    '.ogg',
    '.oga',
    '.opus',
    '.m4a',
    '.m4b',
    '.aif',
    '.aiff',
    '.wma',
    '.amr',
    '.3gp',
    '.webm',
    '.mka',
  };

  // ---------------------------------------------------------------------------
  // Permissions
  // ---------------------------------------------------------------------------

  Future<LibraryAccess> checkAccess() async {
    if (!Platform.isAndroid) return LibraryAccess.granted;
    final statuses = await Future.wait([
      Permission.audio.status,
      Permission.storage.status,
    ]);
    return _combine(statuses);
  }

  /// Requests READ_MEDIA_AUDIO (Android 13+) or READ_EXTERNAL_STORAGE (12 and
  /// below), plus notification permission so the media controls can show.
  Future<LibraryAccess> requestAccess() async {
    if (!Platform.isAndroid) return LibraryAccess.granted;
    final results = await [Permission.audio, Permission.storage].request();
    await Permission.notification.request();
    return _combine(results.values.toList());
  }

  LibraryAccess _combine(List<PermissionStatus> statuses) {
    if (statuses.any((s) => s.isGranted || s.isLimited)) {
      return LibraryAccess.granted;
    }
    if (statuses.any((s) => s.isPermanentlyDenied)) {
      return LibraryAccess.permanentlyDenied;
    }
    return LibraryAccess.denied;
  }

  // ---------------------------------------------------------------------------
  // Scan
  // ---------------------------------------------------------------------------

  Future<ScanSummary> scan({ScanProgress? onProgress}) async {
    final roots = await _storageRoots();
    final artDir = Directory(
      p.join((await getApplicationSupportDirectory()).path, 'artwork'),
    );
    await artDir.create(recursive: true);

    final files = await _findInBackground(roots, audioExtensions.toList());
    final index = await _songs.scanIndex();

    final toParse = <_FoundFile>[];
    final seen = <String>{};
    for (final f in files) {
      seen.add(f.path);
      final known = index[f.path];
      if (known == null ||
          known.modified != f.modified ||
          known.size != f.size) {
        toParse.add(f);
      }
    }
    final deleteIds = [
      for (final entry in index.entries)
        if (!seen.contains(entry.key)) entry.value.id,
    ];

    final inserts = <ScannedTrack>[];
    final updates = <int, ScannedTrack>{};
    const chunkSize = 40;
    onProgress?.call(0, toParse.length);
    for (var i = 0; i < toParse.length; i += chunkSize) {
      final chunk = toParse.sublist(
        i,
        i + chunkSize > toParse.length ? toParse.length : i + chunkSize,
      );
      final parsed = await _parseInBackground(chunk, artDir.path);
      for (final track in parsed) {
        final known = index[track['path']! as String];
        if (known == null) {
          inserts.add(track);
        } else {
          updates[known.id] = track;
        }
      }
      onProgress?.call(i + chunk.length, toParse.length);
    }

    if (inserts.isNotEmpty || updates.isNotEmpty || deleteIds.isNotEmpty) {
      await _songs.applyScan(
        inserts: inserts,
        updates: updates,
        deleteIds: deleteIds,
      );
    }
    return ScanSummary(
      total: files.length,
      added: inserts.length,
      updated: updates.length,
      removed: deleteIds.length,
    );
  }

  Future<List<String>> _storageRoots() async {
    if (Platform.isAndroid) {
      final roots = <String>{};
      try {
        final dirs = await getExternalStorageDirectories() ?? const [];
        for (final d in dirs) {
          final idx = d.path.indexOf('/Android/');
          roots.add(idx > 0 ? d.path.substring(0, idx) : d.path);
        }
      } catch (_) {
        // Fall back to the primary volume below.
      }
      if (roots.isEmpty) roots.add('/storage/emulated/0');
      return roots.toList();
    }
    return [(await getApplicationDocumentsDirectory()).path];
  }
}

// -----------------------------------------------------------------------------
// Isolate entry points (top-level, only sendable data crosses the boundary).
// -----------------------------------------------------------------------------

// Top-level wrappers: closures created here capture only their parameters,
// so nothing unsendable (like the repository) is copied into the isolate.
Future<List<_FoundFile>> _findInBackground(
  List<String> roots,
  List<String> extensions,
) => Isolate.run(() => _findAudioFiles(roots, extensions));

Future<List<ScannedTrack>> _parseInBackground(
  List<_FoundFile> files,
  String artDir,
) => Isolate.run(() => _parseChunk(files, artDir));

class _FoundFile {
  const _FoundFile(this.path, this.modified, this.size);

  final String path;
  final int modified;
  final int size;
}

List<_FoundFile> _findAudioFiles(List<String> roots, List<String> extensions) {
  final exts = extensions.toSet();
  final result = <_FoundFile>[];
  final pending = <Directory>[for (final r in roots) Directory(r)];
  final rootSet = roots.map(p.normalize).toSet();

  while (pending.isNotEmpty) {
    final dir = pending.removeLast();
    final List<FileSystemEntity> entries;
    try {
      entries = dir.listSync(followLinks: false);
    } catch (_) {
      continue; // Unreadable folder (permissions); skip it.
    }
    if (entries.any((e) => p.basename(e.path) == '.nomedia')) continue;

    for (final entity in entries) {
      final name = p.basename(entity.path);
      if (name.startsWith('.')) continue;
      if (entity is Directory) {
        // The Android/ folder holds app data, never user music.
        if (name == 'Android' && rootSet.contains(p.normalize(dir.path))) {
          continue;
        }
        pending.add(entity);
      } else if (entity is File) {
        if (!exts.contains(p.extension(name).toLowerCase())) continue;
        try {
          final stat = entity.statSync();
          if (stat.size < 4096) continue; // Empty / corrupt stubs.
          result.add(
            _FoundFile(
              entity.path,
              stat.modified.millisecondsSinceEpoch,
              stat.size,
            ),
          );
        } catch (_) {
          continue;
        }
      }
    }
  }
  return result;
}

const List<String> _folderArtNames = [
  'cover.jpg',
  'cover.png',
  'folder.jpg',
  'folder.png',
  'front.jpg',
  'front.png',
  'albumart.jpg',
  'album.jpg',
  'Cover.jpg',
  'Folder.jpg',
  'AlbumArt.jpg',
  'Front.jpg',
];

List<ScannedTrack> _parseChunk(List<_FoundFile> files, String artDir) {
  final folderArt = <String, String?>{};
  final result = <ScannedTrack>[];

  for (final f in files) {
    final folder = p.dirname(f.path);
    final fallbackTitle = p.basenameWithoutExtension(f.path);
    String? title, artist, album, albumArtist, genre, artPath;
    int? track, disc, year;
    var durationMs = 0;

    try {
      final meta = readMetadata(File(f.path), getImage: true);
      title = _clean(meta.title);
      artist = _clean(meta.artist);
      album = _clean(meta.album);
      albumArtist = _clean(meta.albumArtist);
      genre = meta.genres.isEmpty ? null : _clean(meta.genres.first);
      track = meta.trackNumber;
      disc = meta.discNumber;
      year = meta.year?.year;
      durationMs = meta.duration?.inMilliseconds ?? 0;
      if (meta.pictures.isNotEmpty) {
        final picture = meta.pictures.firstWhere(
          (pic) => pic.pictureType == PictureType.coverFront,
          orElse: () => meta.pictures.first,
        );
        artPath = _writeArt(
          picture.bytes,
          picture.mimetype,
          artDir,
          // One file per album when tagged, else per track.
          album != null ? '${albumArtist ?? artist ?? ''}|$album' : f.path,
        );
      }
    } catch (_) {
      // Unparseable tags: keep the file playable with filename metadata.
    }

    artPath ??= folderArt.putIfAbsent(folder, () => _findFolderArt(folder));

    result.add({
      'path': f.path,
      'title': title ?? fallbackTitle,
      'artist': artist,
      'album': album,
      'album_artist': albumArtist,
      'genre': genre,
      'track_number': track,
      'disc_number': disc,
      'year': year,
      'duration_ms': durationMs,
      'folder': folder,
      'art_path': artPath,
      'file_modified': f.modified,
      'file_size': f.size,
    });
  }
  return result;
}

String? _clean(String? value) {
  if (value == null) return null;
  final cleaned = value.replaceAll('\u0000', '').trim();
  return cleaned.isEmpty ? null : cleaned;
}

String? _writeArt(List<int> bytes, String mime, String artDir, String key) {
  if (bytes.length < 64) return null;
  final ext = mime.contains('png') ? 'png' : 'jpg';
  final file = File(p.join(artDir, 'art_${_fnv1a(key)}.$ext'));
  try {
    if (!file.existsSync() || file.lengthSync() != bytes.length) {
      file.writeAsBytesSync(bytes, flush: false);
    }
    return file.path;
  } catch (_) {
    return null;
  }
}

String? _findFolderArt(String folder) {
  for (final name in _folderArtNames) {
    final candidate = File(p.join(folder, name));
    if (candidate.existsSync()) return candidate.path;
  }
  return null;
}

/// Stable 64-bit FNV-1a hash (String.hashCode is not stable across runs).
String _fnv1a(String input) {
  var hash = 0xcbf29ce484222325;
  for (final byte in utf8.encode(input)) {
    hash ^= byte;
    hash = (hash * 0x100000001b3) & 0xFFFFFFFFFFFFFFFF;
  }
  return hash.toUnsigned(64).toRadixString(16);
}
