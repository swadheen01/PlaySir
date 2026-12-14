import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/database/database_providers.dart';
import '../../core/database/models.dart';
import '../../core/widgets/artwork.dart';
import '../../core/widgets/glass.dart';
import '../../core/widgets/ui_helpers.dart';
import '../library/collection_pages.dart';

/// Creates a playlist through a name dialog. Returns its id.
Future<int?> createPlaylistFlow(BuildContext context, WidgetRef ref) async {
  final name = await showTextInputDialog(
    context,
    title: 'New playlist',
    hint: 'Playlist name',
    confirmLabel: 'Create',
  );
  if (name == null) return null;
  final id = await ref.read(playlistRepositoryProvider).create(name);
  ref.read(playlistsRevisionProvider.notifier).bump();
  return id;
}

/// Lets the user pick (or create) a playlist and adds [songs] to it.
Future<void> showAddToPlaylistSheet(
  BuildContext context,
  WidgetRef ref,
  List<Song> songs,
) async {
  if (songs.isEmpty) return;
  final playlistId = await showGlassSheet<int>(
    context,
    builder: (_) => const _PlaylistPicker(),
  );
  if (!context.mounted) return;

  int? targetId = playlistId;
  if (playlistId == -1) targetId = await createPlaylistFlow(context, ref);
  if (targetId == null) return;

  final added = await ref
      .read(playlistRepositoryProvider)
      .addSongs(targetId, songs.map((s) => s.id).toList());
  ref.read(playlistsRevisionProvider.notifier).bump();
  if (!context.mounted) return;
  final skipped = songs.length - added;
  showToast(
    context,
    added == 0
        ? 'Already in this playlist'
        : 'Added ${songCountLabel(added)}'
              '${skipped > 0 ? ' ($skipped already there)' : ''}',
  );
}

class _PlaylistPicker extends ConsumerWidget {
  const _PlaylistPicker();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final playlists = ref.watch(playlistsProvider).value ?? const <Playlist>[];
    final theme = Theme.of(context);
    return ListView(
      shrinkWrap: true,
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 4, 8, 12),
          child: Text('Add to playlist', style: theme.textTheme.titleLarge),
        ),
        ListTile(
          leading: GlassPanel(
            radius: 14,
            blur: false,
            width: 48,
            height: 48,
            child: Icon(Icons.add_rounded, color: theme.colorScheme.primary),
          ),
          title: const Text('New playlist'),
          onTap: () => Navigator.of(context).pop(-1),
        ),
        for (final p in playlists)
          ListTile(
            leading: Artwork(
              path: p.artPath,
              size: 48,
              radius: 14,
              icon: Icons.queue_music_rounded,
            ),
            title: Text(p.name, maxLines: 1, overflow: TextOverflow.ellipsis),
            subtitle: Text(songCountLabel(p.songCount)),
            onTap: () => Navigator.of(context).pop(p.id),
          ),
      ],
    );
  }
}
