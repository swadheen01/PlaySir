import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/database/models.dart';
import '../../core/utils/duration_format.dart';
import '../../core/widgets/artwork.dart';
import '../../core/widgets/glass.dart';
import '../../core/widgets/ui_helpers.dart';
import '../player/playback_actions.dart';
import 'hidden_folders_page.dart';
import 'library_providers.dart';
import 'song_file_actions.dart';

/// Lower-cased letters and digits only, without "(1)", "copy", "- 2" endings
/// and leading track numbers, so "01 - Song (1).mp3" matches "Song".
String _normalise(String text) {
  var t = text.toLowerCase();
  t = t.replaceAll(RegExp(r'^\s*\d{1,3}\s*[-._)]\s*'), '');
  t = t.replaceAll(RegExp(r'[\(\[]\s*(\d+|copy|duplicate)\s*[\)\]]'), '');
  t = t.replaceAll(RegExp(r'\s+-\s*(copy|\d+)\s*$'), '');
  t = t.replaceAll(RegExp(r'\s+copy\s*$'), '');
  return t.replaceAll(RegExp(r'[^\p{L}\p{N}]', unicode: true), '');
}

/// Groups of songs that are probably the same recording: same title and
/// artist with nearly the same length, or byte-for-byte the same size and
/// length under different names.
List<List<Song>> findDuplicates(List<Song> songs) {
  final parent = List<int>.generate(songs.length, (i) => i);
  int find(int i) {
    while (parent[i] != i) {
      parent[i] = parent[parent[i]];
      i = parent[i];
    }
    return i;
  }

  void union(int a, int b) => parent[find(a)] = find(b);

  // 1. Same normalised title + artist, durations within 3 seconds.
  final byName = <String, List<int>>{};
  for (var i = 0; i < songs.length; i++) {
    final title = _normalise(songs[i].title);
    if (title.isEmpty) continue;
    final key = '$title|${_normalise(songs[i].displayArtist)}';
    (byName[key] ??= []).add(i);
  }
  for (final group in byName.values) {
    for (var x = 0; x < group.length; x++) {
      for (var y = x + 1; y < group.length; y++) {
        final a = songs[group[x]], b = songs[group[y]];
        final unknown = a.durationMs == 0 || b.durationMs == 0;
        if (unknown || (a.durationMs - b.durationMs).abs() <= 3000) {
          union(group[x], group[y]);
        }
      }
    }
  }

  // 2. Identical size and duration: the same file copied under another name.
  final bySize = <String, int>{};
  for (var i = 0; i < songs.length; i++) {
    final s = songs[i];
    if (s.fileSize <= 0 || s.durationMs <= 0) continue;
    final key = '${s.fileSize}|${s.durationMs ~/ 1000}';
    final other = bySize[key];
    if (other == null) {
      bySize[key] = i;
    } else {
      union(i, other);
    }
  }

  final groups = <int, List<Song>>{};
  for (var i = 0; i < songs.length; i++) {
    (groups[find(i)] ??= []).add(songs[i]);
  }
  return groups.values.where((g) => g.length > 1).map((g) {
    // The copy to keep goes first: most played, then the biggest file
    // (usually the best quality), then the oldest in the library.
    return g..sort((a, b) {
      final plays = b.playCount.compareTo(a.playCount);
      if (plays != 0) return plays;
      final size = b.fileSize.compareTo(a.fileSize);
      if (size != 0) return size;
      return a.dateAdded.compareTo(b.dateAdded);
    });
  }).toList()..sort(
    (a, b) =>
        a.first.title.toLowerCase().compareTo(b.first.title.toLowerCase()),
  );
}

String _size(int bytes) => bytes <= 0
    ? '? MB'
    : bytes >= 1024 * 1024
    ? '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB'
    : '${(bytes / 1024).toStringAsFixed(0)} KB';

/// Lists likely duplicates and deletes the extra copies.
class DuplicatesPage extends ConsumerStatefulWidget {
  const DuplicatesPage({super.key});

  @override
  ConsumerState<DuplicatesPage> createState() => _DuplicatesPageState();
}

class _DuplicatesPageState extends ConsumerState<DuplicatesPage> {
  final Set<int> _marked = {};
  List<Song>? _source;
  List<List<Song>> _groups = const [];
  bool _deleting = false;

  /// Regroups only when the library list itself changes.
  List<List<Song>> _groupsFor(List<Song> songs) {
    if (!identical(songs, _source)) {
      _source = songs;
      _groups = findDuplicates(songs);
      final ids = {for (final g in _groups) ...g.map((s) => s.id)};
      _marked.retainAll(ids);
    }
    return _groups;
  }

  /// Marks every copy except the first (recommended) one in each group.
  void _markExtras() {
    setState(() {
      _marked
        ..clear()
        ..addAll([for (final g in _groups) ...g.skip(1).map((s) => s.id)]);
    });
  }

  Future<void> _deleteMarked() async {
    final songs = [
      for (final g in _groups) ...g.where((s) => _marked.contains(s.id)),
    ];
    setState(() => _deleting = true);
    await deleteSongsFromDevice(context, ref, songs);
    if (!mounted) return;
    setState(() => _deleting = false);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final songs = ref.watch(allSongsProvider).value;
    final groups = songs == null ? null : _groupsFor(songs);
    final playback = ref.read(playbackActionsProvider);
    final extraCount = groups?.fold<int>(0, (n, g) => n + g.length - 1) ?? 0;

    return GlassPage(
      appBar: AppBar(
        title: const Text('Duplicate songs'),
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        actions: [
          if (groups != null && groups.isNotEmpty)
            TextButton(
              onPressed: _marked.isEmpty
                  ? _markExtras
                  : () => setState(_marked.clear),
              child: Text(_marked.isEmpty ? 'Select extras' : 'Clear'),
            ),
        ],
      ),
      body: groups == null
          ? const Center(child: CircularProgressIndicator())
          : groups.isEmpty
          ? const GlassMessage(
              icon: Icons.verified_rounded,
              title: 'No duplicates found',
              message: 'Every song in your library is unique.',
            )
          : Stack(
              children: [
                ListView(
                  padding: EdgeInsets.fromLTRB(
                    16,
                    4,
                    16,
                    shellBottomPadding(context) + 40,
                  ),
                  children: [
                    Text(
                      '${groups.length} songs have copies · $extraCount extra files. '
                      'The first copy in each group is the one to keep (most played, '
                      'then largest file).',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.onSurface.withValues(
                          alpha: 0.7,
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    for (final group in groups) ...[
                      GlassPanel(
                        blur: false,
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        child: Column(
                          children: [
                            for (var i = 0; i < group.length; i++)
                              CheckboxListTile(
                                value: _marked.contains(group[i].id),
                                onChanged: (v) => setState(
                                  () => v == true
                                      ? _marked.add(group[i].id)
                                      : _marked.remove(group[i].id),
                                ),
                                secondary: GestureDetector(
                                  onTap: () => playback.playSongs([group[i]]),
                                  child: Artwork(
                                    path: group[i].artPath,
                                    size: 44,
                                    radius: 12,
                                  ),
                                ),
                                title: Text(
                                  group[i].title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontWeight: i == 0
                                        ? FontWeight.w700
                                        : FontWeight.w500,
                                  ),
                                ),
                                subtitle: Text(
                                  [
                                    if (i == 0) 'Keep',
                                    group[i].extension,
                                    _size(group[i].fileSize),
                                    if (group[i].durationMs > 0)
                                      group[i].duration.toTimestamp(),
                                    if (group[i].playCount > 0)
                                      '${group[i].playCount} plays',
                                    friendlyFolderPath(group[i].folder),
                                  ].join(' · '),
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 10),
                    ],
                  ],
                ),
                if (_marked.isNotEmpty)
                  Positioned(
                    left: 16,
                    right: 16,
                    bottom: shellBottomPadding(context) - 40,
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: theme.colorScheme.error,
                        foregroundColor: theme.colorScheme.onError,
                        minimumSize: const Size.fromHeight(52),
                      ),
                      onPressed: _deleting ? null : _deleteMarked,
                      icon: const Icon(Icons.delete_outline_rounded),
                      label: Text(
                        'Delete ${_marked.length} '
                        '${_marked.length == 1 ? 'file' : 'files'}',
                      ),
                    ),
                  ),
              ],
            ),
    );
  }
}
