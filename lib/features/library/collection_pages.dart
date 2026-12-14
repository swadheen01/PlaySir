import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/database/models.dart';
import '../../core/utils/duration_format.dart';
import '../../core/widgets/artwork.dart';
import '../../core/widgets/glass.dart';
import '../../core/widgets/ui_helpers.dart';
import '../player/playback_actions.dart';
import 'hidden_folders_page.dart';
import 'widgets/song_actions_sheet.dart';
import 'widgets/song_selection.dart';
import 'widgets/song_tile.dart';

String songCountLabel(int count) => count == 1 ? '1 song' : '$count songs';

/// Big artwork, title, subtitle and Play / Shuffle buttons.
class CollectionHeader extends ConsumerWidget {
  const CollectionHeader({
    super.key,
    required this.title,
    required this.subtitle,
    required this.songs,
    this.artPath,
    this.circleArt = false,
    this.placeholderIcon = Icons.album_rounded,
    this.art,
    this.actions = const [],
    this.showBack = true,
  });

  final String title;
  final String subtitle;
  final List<Song> songs;
  final String? artPath;
  final bool circleArt;
  final IconData placeholderIcon;

  /// Custom art widget, replaces [artPath].
  final Widget? art;
  final List<Widget> actions;
  final bool showBack;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final playback = ref.read(playbackActionsProvider);
    final size = (MediaQuery.sizeOf(context).width * 0.52).clamp(150.0, 230.0);

    return SafeArea(
      bottom: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
        child: Column(
          children: [
            Row(
              children: [
                if (showBack)
                  GlassIconButton(
                    icon: Icons.arrow_back_rounded,
                    tooltip: 'Back',
                    onPressed: () => Navigator.of(context).maybePop(),
                  ),
                const Spacer(),
                ...actions,
              ],
            ),
            const SizedBox(height: 12),
            DecoratedBox(
              decoration: BoxDecoration(
                shape: circleArt ? BoxShape.circle : BoxShape.rectangle,
                borderRadius: circleArt ? null : BorderRadius.circular(28),
                boxShadow: [
                  BoxShadow(
                    color: theme.colorScheme.primary.withValues(alpha: 0.35),
                    blurRadius: 40,
                    offset: const Offset(0, 12),
                  ),
                ],
              ),
              child:
                  art ??
                  Artwork(
                    path: artPath,
                    size: size,
                    radius: 28,
                    circle: circleArt,
                    icon: placeholderIcon,
                  ),
            ),
            const SizedBox(height: 18),
            Text(
              title,
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.headlineSmall?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              subtitle,
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurface.withValues(alpha: 0.65),
              ),
            ),
            const SizedBox(height: 18),
            Row(
              children: [
                Expanded(
                  child: GlassButton(
                    label: 'Play',
                    icon: Icons.play_arrow_rounded,
                    primary: true,
                    expand: true,
                    onPressed: songs.isEmpty
                        ? null
                        : () => playback.playSongs(songs),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: GlassButton(
                    label: 'Shuffle',
                    icon: Icons.shuffle_rounded,
                    expand: true,
                    onPressed: songs.isEmpty
                        ? null
                        : () => playback.shuffleSongs(songs),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// A full page listing a fixed set of songs under a [CollectionHeader].
class SongCollectionPage extends ConsumerWidget {
  const SongCollectionPage({
    super.key,
    required this.title,
    required this.subtitle,
    required this.songs,
    this.artPath,
    this.circleArt = false,
    this.placeholderIcon = Icons.album_rounded,
    this.art,
    this.numbered = false,
    this.trailingText,
    this.extraActions,
    this.headerActions = const [],
    this.emptyTitle = 'Nothing here yet',
    this.emptyMessage,
  });

  final String title;
  final String subtitle;
  final List<Song> songs;
  final String? artPath;
  final bool circleArt;
  final IconData placeholderIcon;
  final Widget? art;
  final bool numbered;
  final String? Function(Song song)? trailingText;
  final List<SongMenuAction> Function(Song song)? extraActions;
  final List<Widget> headerActions;
  final String emptyTitle;
  final String? emptyMessage;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final playback = ref.read(playbackActionsProvider);
    return GlassPage(
      body: SongSelectionHost(
        songs: songs,
        barTop: MediaQuery.paddingOf(context).top + 4,
        child: CustomScrollView(
          slivers: [
            SliverToBoxAdapter(
              child: CollectionHeader(
                title: title,
                subtitle: subtitle,
                songs: songs,
                artPath: artPath,
                circleArt: circleArt,
                placeholderIcon: placeholderIcon,
                art: art,
                actions: headerActions,
              ),
            ),
            if (songs.isEmpty)
              SliverToBoxAdapter(
                child: GlassMessage(
                  icon: placeholderIcon,
                  title: emptyTitle,
                  message: emptyMessage,
                ),
              )
            else
              SliverFixedExtentList(
                itemExtent: SongTile.height,
                delegate: SliverChildBuilderDelegate((context, i) {
                  final song = songs[i];
                  return SongTile(
                    song: song,
                    leadingNumber: numbered
                        ? (song.trackNumber ?? i + 1)
                        : null,
                    trailingText: trailingText?.call(song),
                    extraActions: extraActions?.call(song) ?? const [],
                    onTap: () => playback.playSongs(songs, index: i),
                  );
                }, childCount: songs.length),
              ),
            SliverToBoxAdapter(
              child: SizedBox(height: shellBottomPadding(context)),
            ),
          ],
        ),
      ),
    );
  }
}

class AlbumPage extends StatelessWidget {
  const AlbumPage({super.key, required this.album});

  final Album album;

  @override
  Widget build(BuildContext context) {
    final parts = [
      album.artist,
      if (album.year != null) '${album.year}',
      songCountLabel(album.songs.length),
      album.duration.toListeningTotal(),
    ];
    return SongCollectionPage(
      title: album.title,
      subtitle: parts.join(' · '),
      songs: album.songs,
      artPath: album.artPath,
      numbered: album.songs.any((s) => s.trackNumber != null),
    );
  }
}

class ArtistPage extends StatelessWidget {
  const ArtistPage({super.key, required this.artist});

  final Artist artist;

  @override
  Widget build(BuildContext context) {
    return SongCollectionPage(
      title: artist.name,
      subtitle:
          '${artist.albumCount == 1 ? '1 album' : '${artist.albumCount} albums'}'
          ' · ${songCountLabel(artist.songs.length)}',
      songs: artist.songs,
      artPath: artist.artPath,
      circleArt: true,
      placeholderIcon: Icons.person_rounded,
    );
  }
}

class FolderPage extends ConsumerWidget {
  const FolderPage({super.key, required this.folder});

  final MusicFolder folder;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return SongCollectionPage(
      title: folder.name,
      subtitle: '${songCountLabel(folder.songs.length)}\n${folder.parent}',
      songs: folder.songs,
      placeholderIcon: Icons.folder_rounded,
      art: const _FolderArt(),
      headerActions: [
        GlassIconButton(
          icon: Icons.visibility_off_outlined,
          tooltip: 'Hide this folder',
          onPressed: () {
            Navigator.of(context).maybePop();
            hideFolderWithUndo(context, ref, folder.path);
          },
        ),
      ],
    );
  }
}

class _FolderArt extends StatelessWidget {
  const _FolderArt();

  @override
  Widget build(BuildContext context) {
    final size = (MediaQuery.sizeOf(context).width * 0.42).clamp(130.0, 190.0);
    return GlassPanel(
      radius: 28,
      width: size,
      height: size,
      child: Icon(
        Icons.folder_rounded,
        size: size * 0.45,
        color: Theme.of(context).colorScheme.primary,
      ),
    );
  }
}
