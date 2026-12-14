import 'dart:io';
import 'dart:isolate';

import 'package:audio_metadata_reader/audio_metadata_reader.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../core/database/database_providers.dart';
import '../../core/database/models.dart';
import '../../core/platform/native_bridge.dart';
import '../../core/widgets/artwork.dart';
import '../../core/widgets/glass.dart';
import '../../core/widgets/ui_helpers.dart';

/// Edited tag values.
class TagValues {
  const TagValues({
    required this.title,
    this.artist,
    this.album,
    this.genre,
    this.year,
    this.track,
  });

  final String title;
  final String? artist;
  final String? album;
  final String? genre;
  final int? year;
  final int? track;
}

/// Writes [values] into a copy of the file at [source] saved as [copy], and
/// reports whether the copy now carries the new title (false when the format
/// or file has no writable tag block).
bool _writeTagsToCopy(String source, String copy, TagValues values) {
  File(source).copySync(copy);
  final file = File(copy);
  updateMetadata(file, (meta) {
    meta.setTitle(values.title);
    meta.setArtist(values.artist);
    meta.setAlbum(values.album);
    meta.setGenres(values.genre == null ? const [] : [values.genre!]);
    meta.setYear(values.year == null ? null : DateTime(values.year!));
    meta.setTrackNumber(values.track);
  });
  final check = readMetadata(file);
  return check.title?.trim() == values.title.trim();
}

// Top-level so the isolate closure captures only these parameters.
Future<bool> _writeInBackground(String source, String copy, TagValues values) =>
    Isolate.run(() => _writeTagsToCopy(source, copy, values));

/// Edit title, artist, album, genre, year and track number of a song.
///
/// The tags are written into the file itself when its format allows it; on
/// Android 11+ the system asks once for permission to change the file.
class TagEditorPage extends ConsumerStatefulWidget {
  const TagEditorPage({super.key, required this.song});

  final Song song;

  @override
  ConsumerState<TagEditorPage> createState() => _TagEditorPageState();
}

class _TagEditorPageState extends ConsumerState<TagEditorPage> {
  late final _title = TextEditingController(text: widget.song.title);
  late final _artist = TextEditingController(text: widget.song.artist ?? '');
  late final _album = TextEditingController(text: widget.song.album ?? '');
  late final _genre = TextEditingController(text: widget.song.genre ?? '');
  late final _year = TextEditingController(
    text: widget.song.year?.toString() ?? '',
  );
  late final _track = TextEditingController(
    text: widget.song.trackNumber?.toString() ?? '',
  );
  final _form = GlobalKey<FormState>();
  bool _saving = false;

  @override
  void dispose() {
    for (final c in [_title, _artist, _album, _genre, _year, _track]) {
      c.dispose();
    }
    super.dispose();
  }

  String? _text(TextEditingController c) {
    final v = c.text.trim();
    return v.isEmpty ? null : v;
  }

  Future<void> _save() async {
    if (!(_form.currentState?.validate() ?? false)) return;
    final values = TagValues(
      title: _title.text.trim(),
      artist: _text(_artist),
      album: _text(_album),
      genre: _text(_genre),
      year: int.tryParse(_year.text.trim()),
      track: int.tryParse(_track.text.trim()),
    );
    setState(() => _saving = true);
    final song = widget.song;
    final repo = ref.read(songRepositoryProvider);
    final dbValues = <String, Object?>{
      'title': values.title,
      'artist': values.artist,
      'album': values.album,
      'genre': values.genre,
      'year': values.year,
      'track_number': values.track,
    };

    var writtenToFile = false;
    String? copyPath;
    try {
      final dir = await getTemporaryDirectory();
      copyPath = p.join(dir.path, 'tag_edit${p.extension(song.path)}');
      final source = song.path;
      final target = copyPath;
      final tagged = await _writeInBackground(source, target, values);
      if (tagged) {
        writtenToFile = await NativeBridge.instance.writeFile(
          target: song.path,
          source: copyPath,
        );
      }
    } catch (_) {
      writtenToFile = false;
    } finally {
      if (copyPath != null) {
        try {
          await File(copyPath).delete();
        } catch (_) {}
      }
    }

    if (!mounted) return;
    if (writtenToFile) {
      // Remember the file's new size/time so the next scan keeps these tags.
      final stat = await File(song.path).stat();
      dbValues['file_modified'] = stat.modified.millisecondsSinceEpoch;
      dbValues['file_size'] = stat.size;
    } else {
      final keep = await confirmDialog(
        context,
        title: "Couldn't change the file",
        message:
            "This file's tags can't be written (unsupported format or no "
            'permission). Save the changes in PlaySir only? Other apps will '
            'still show the old tags.',
        confirmLabel: 'Save in PlaySir',
      );
      if (!keep) {
        if (mounted) setState(() => _saving = false);
        return;
      }
    }
    await repo.updateTags(song.id, dbValues);
    ref.read(libraryRevisionProvider.notifier).bump();
    if (!mounted) return;
    showToast(
      context,
      writtenToFile ? 'Tags saved to the file' : 'Tags saved in PlaySir',
    );
    Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    InputDecoration deco(String label, IconData icon) =>
        InputDecoration(labelText: label, prefixIcon: Icon(icon));

    return GlassPage(
      appBar: AppBar(
        title: const Text('Edit tags'),
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: _saving
                ? const SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(strokeWidth: 2.4),
                  )
                : FilledButton.icon(
                    onPressed: _save,
                    icon: const Icon(Icons.check_rounded),
                    label: const Text('Save'),
                  ),
          ),
        ],
      ),
      body: Form(
        key: _form,
        child: ListView(
          padding: EdgeInsets.fromLTRB(16, 8, 16, shellBottomPadding(context)),
          children: [
            GlassPanel(
              blur: false,
              padding: const EdgeInsets.all(14),
              child: Row(
                children: [
                  Artwork(path: widget.song.artPath, size: 64, radius: 16),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          p.basename(widget.song.path),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleSmall,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          widget.song.extension,
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: theme.colorScheme.primary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _title,
              decoration: deco('Title', Icons.title_rounded),
              textCapitalization: TextCapitalization.words,
              validator: (v) =>
                  (v ?? '').trim().isEmpty ? 'A title is required' : null,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _artist,
              decoration: deco('Artist', Icons.person_rounded),
              textCapitalization: TextCapitalization.words,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _album,
              decoration: deco('Album', Icons.album_rounded),
              textCapitalization: TextCapitalization.words,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _genre,
              decoration: deco('Genre', Icons.category_rounded),
              textCapitalization: TextCapitalization.words,
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: TextFormField(
                    controller: _year,
                    decoration: deco('Year', Icons.event_rounded),
                    keyboardType: TextInputType.number,
                    validator: (v) {
                      final text = (v ?? '').trim();
                      if (text.isEmpty) return null;
                      final year = int.tryParse(text);
                      return year == null || year < 1000 || year > 2999
                          ? 'Use 4 digits'
                          : null;
                    },
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextFormField(
                    controller: _track,
                    decoration: deco(
                      'Track no.',
                      Icons.format_list_numbered_rounded,
                    ),
                    keyboardType: TextInputType.number,
                    validator: (v) {
                      final text = (v ?? '').trim();
                      if (text.isEmpty) return null;
                      final n = int.tryParse(text);
                      return n == null || n < 0 || n > 999 ? 'Invalid' : null;
                    },
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Text(
              'Changes are written into the file (MP3, M4A, FLAC, WAV). '
              'Android may ask once for permission to modify it.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurface.withValues(alpha: 0.6),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
