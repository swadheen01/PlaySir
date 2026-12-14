import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/database/database_providers.dart';
import '../../core/database/models.dart';
import '../../core/widgets/artwork.dart';
import '../../core/widgets/glass.dart';
import '../../core/widgets/ui_helpers.dart';
import '../library/collection_pages.dart';
import 'add_to_playlist_sheet.dart';
import 'playlist_detail_page.dart';
import 'smart_playlist_page.dart';

class PlaylistsScreen extends ConsumerWidget {
  const PlaylistsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final playlists = ref.watch(playlistsProvider).value ?? const <Playlist>[];
    final favoriteCount = ref.watch(favoriteIdsProvider).value?.length ?? 0;

    Future<void> create() async {
      final id = await createPlaylistFlow(context, ref);
      if (id != null && context.mounted) {
        Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => PlaylistDetailPage(playlistId: id),
          ),
        );
      }
    }

    return GlassPage(
      body: CustomScrollView(
        slivers: [
          SliverToBoxAdapter(
            child: SafeArea(
              bottom: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 16, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Playlists',
                        style: theme.textTheme.headlineMedium,
                      ),
                    ),
                    GlassIconButton(
                      icon: Icons.add_rounded,
                      tooltip: 'New playlist',
                      onPressed: create,
                    ),
                  ],
                ),
              ),
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            sliver: SliverGrid.count(
              crossAxisCount: 2,
              mainAxisSpacing: 12,
              crossAxisSpacing: 12,
              childAspectRatio: 1.45,
              children: [
                for (final kind in SmartPlaylistKind.values)
                  _SmartCard(
                    kind: kind,
                    subtitle: kind == SmartPlaylistKind.favorites
                        ? songCountLabel(favoriteCount)
                        : kind.subtitle,
                  ),
              ],
            ),
          ),
          SectionHeader(
            'Your playlists',
            trailing: Text(
              '${playlists.length}',
              style: theme.textTheme.labelLarge?.copyWith(
                color: theme.colorScheme.onSurface.withValues(alpha: 0.6),
              ),
            ),
            padding: const EdgeInsets.fromLTRB(20, 24, 20, 8),
          ).toSliver(),
          if (playlists.isEmpty)
            SliverToBoxAdapter(
              child: GlassMessage(
                icon: Icons.queue_music_rounded,
                title: 'No playlists yet',
                message:
                    'Group songs for any mood. Add songs from any song menu.',
                action: GlassButton(
                  label: 'Create playlist',
                  icon: Icons.add_rounded,
                  primary: true,
                  onPressed: create,
                ),
              ),
            )
          else
            SliverList.builder(
              itemCount: playlists.length,
              itemBuilder: (context, i) =>
                  _PlaylistTile(playlist: playlists[i]),
            ),
          SliverToBoxAdapter(
            child: SizedBox(height: shellBottomPadding(context)),
          ),
        ],
      ),
    );
  }
}

extension on Widget {
  Widget toSliver() => SliverToBoxAdapter(child: this);
}

class _SmartCard extends StatelessWidget {
  const _SmartCard({required this.kind, required this.subtitle});

  final SmartPlaylistKind kind;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return GlassPanel(
      blur: false,
      radius: 24,
      tint: scheme.primary.withValues(alpha: 0.10),
      padding: const EdgeInsets.all(14),
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute<void>(builder: (_) => SmartPlaylistPage(kind: kind)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: LinearGradient(
                colors: [scheme.primary, scheme.tertiary],
              ),
            ),
            child: Icon(kind.icon, color: scheme.onPrimary, size: 22),
          ),
          const Spacer(),
          Text(
            kind.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          Text(
            subtitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodySmall?.copyWith(
              color: scheme.onSurface.withValues(alpha: 0.6),
            ),
          ),
        ],
      ),
    );
  }
}

class _PlaylistTile extends ConsumerWidget {
  const _PlaylistTile({required this.playlist});

  final Playlist playlist;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(18),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => PlaylistDetailPage(playlistId: playlist.id),
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(8, 8, 0, 8),
            child: Row(
              children: [
                Artwork(
                  path: playlist.artPath,
                  size: 56,
                  radius: 16,
                  icon: Icons.queue_music_rounded,
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        playlist.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyLarge?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      Text(
                        songCountLabel(playlist.songCount),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurface.withValues(
                            alpha: 0.6,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                PlaylistMenuButton(playlist: playlist),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Rename / delete menu shared by the list tile and the detail page.
class PlaylistMenuButton extends ConsumerWidget {
  const PlaylistMenuButton({super.key, required this.playlist, this.onDeleted});

  final Playlist playlist;
  final VoidCallback? onDeleted;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return PopupMenuButton<String>(
      tooltip: 'Playlist options',
      icon: const Icon(Icons.more_vert_rounded),
      onSelected: (value) async {
        final repo = ref.read(playlistRepositoryProvider);
        if (value == 'rename') {
          final name = await showTextInputDialog(
            context,
            title: 'Rename playlist',
            initialValue: playlist.name,
          );
          if (name == null) return;
          await repo.rename(playlist.id, name);
          ref.read(playlistsRevisionProvider.notifier).bump();
        } else if (value == 'delete') {
          final ok = await confirmDialog(
            context,
            title: 'Delete "${playlist.name}"?',
            message: 'The playlist is removed. Your songs stay in the library.',
          );
          if (!ok) return;
          await repo.delete(playlist.id);
          ref.read(playlistsRevisionProvider.notifier).bump();
          onDeleted?.call();
        }
      },
      itemBuilder: (context) => const [
        PopupMenuItem(
          value: 'rename',
          child: ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.edit_rounded),
            title: Text('Rename'),
          ),
        ),
        PopupMenuItem(
          value: 'delete',
          child: ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.delete_outline_rounded),
            title: Text('Delete'),
          ),
        ),
      ],
    );
  }
}
