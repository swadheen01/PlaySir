import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/database/models.dart';
import '../../core/widgets/artwork.dart';
import '../../core/widgets/glass.dart';
import '../library/library_providers.dart';

/// Multi-select song picker. Pops with the selected song ids.
class SongPickerPage extends ConsumerStatefulWidget {
  const SongPickerPage({super.key, this.excludeIds = const {}});

  final Set<int> excludeIds;

  @override
  ConsumerState<SongPickerPage> createState() => _SongPickerPageState();
}

class _SongPickerPageState extends ConsumerState<SongPickerPage> {
  final Set<int> _selected = {};
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final all = ref.watch(librarySongsProvider).value ?? const <Song>[];
    final tokens = _query
        .toLowerCase()
        .split(RegExp(r'\s+'))
        .where((t) => t.isNotEmpty);
    final songs = all
        .where((s) => !widget.excludeIds.contains(s.id))
        .where((s) => tokens.every(s.searchKey.contains))
        .toList();

    return GlassPage(
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
              child: Row(
                children: [
                  GlassIconButton(
                    icon: Icons.close_rounded,
                    tooltip: 'Cancel',
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text('Add songs', style: theme.textTheme.titleLarge),
                  ),
                  GlassButton(
                    label: _selected.isEmpty
                        ? 'Add'
                        : 'Add ${_selected.length}',
                    icon: Icons.check_rounded,
                    primary: true,
                    height: 42,
                    onPressed: _selected.isEmpty
                        ? null
                        : () => Navigator.of(context).pop(_selected.toList()),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: TextField(
                onChanged: (v) => setState(() => _query = v),
                decoration: const InputDecoration(
                  hintText: 'Search',
                  prefixIcon: Icon(Icons.search_rounded),
                  isDense: true,
                ),
              ),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: ListView.builder(
                itemCount: songs.length,
                itemExtent: 68,
                itemBuilder: (context, i) {
                  final song = songs[i];
                  final selected = _selected.contains(song.id);
                  return CheckboxListTile(
                    value: selected,
                    onChanged: (_) => setState(() {
                      selected
                          ? _selected.remove(song.id)
                          : _selected.add(song.id);
                    }),
                    secondary: Artwork(
                      path: song.artPath,
                      size: 46,
                      radius: 12,
                    ),
                    title: Text(
                      song.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: Text(
                      song.displayArtist,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
