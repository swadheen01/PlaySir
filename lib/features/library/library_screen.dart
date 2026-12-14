import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/shell_navigation.dart';
import '../../core/database/database_providers.dart';
import '../../core/database/models.dart';
import '../../core/settings/app_settings.dart';
import '../../core/utils/duration_format.dart';
import '../../core/widgets/artwork.dart';
import '../../core/widgets/glass.dart';
import '../../core/widgets/ui_helpers.dart';
import '../player/playback_actions.dart';
import '../stats/stats_screen.dart';
import 'collection_pages.dart';
import 'hidden_folders_page.dart';
import 'library_providers.dart';
import 'library_scanner.dart';
import 'search_screen.dart';
import 'widgets/song_selection.dart';
import 'widgets/song_tile.dart';

class LibraryScreen extends ConsumerWidget {
  const LibraryScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final scan = ref.watch(scanControllerProvider);

    return DefaultTabController(
      length: 4,
      child: GlassPage(
        body: SafeArea(
          bottom: false,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 16, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Library',
                        style: theme.textTheme.headlineMedium,
                      ),
                    ),
                    if (scan.scanning)
                      Padding(
                        padding: const EdgeInsets.only(right: 12),
                        child: SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                            strokeWidth: 2.4,
                            value: scan.progress,
                          ),
                        ),
                      ),
                    const _LibraryMenu(),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: GlassPanel(
                  radius: 22,
                  blur: false,
                  height: 48,
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const SearchScreen(),
                    ),
                  ),
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Row(
                    children: [
                      Icon(
                        Icons.search_rounded,
                        color: theme.colorScheme.onSurface.withValues(
                          alpha: 0.7,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Text(
                        'Search songs, albums, artists',
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: theme.colorScheme.onSurface.withValues(
                            alpha: 0.6,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: GlassPanel(
                  radius: 24,
                  blur: false,
                  padding: const EdgeInsets.all(4),
                  child: const TabBar(
                    tabs: [
                      Tab(text: 'Songs', height: 38),
                      Tab(text: 'Albums', height: 38),
                      Tab(text: 'Artists', height: 38),
                      Tab(text: 'Folders', height: 38),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 4),
              const Expanded(
                child: _LibraryGate(
                  child: TabBarView(
                    children: [
                      _SongsTab(),
                      _AlbumsTab(),
                      _ArtistsTab(),
                      _FoldersTab(),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _LibraryMenu extends ConsumerWidget {
  const _LibraryMenu();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sort = ref.watch(settingsProvider.select((s) => s.songSort));
    final listened =
        ref.watch(liveListeningTimeProvider).value ??
        ref.watch(statsRecorderProvider).lifetime;
    final songs = ref.watch(librarySongsProvider).value ?? const <Song>[];
    final libraryLength = songs.fold<Duration>(
      Duration.zero,
      (total, song) => total + song.duration,
    );
    final theme = Theme.of(context);
    final dim = theme.colorScheme.onSurface.withValues(alpha: 0.6);

    return PopupMenuButton<Object>(
      tooltip: 'Menu',
      onSelected: (value) async {
        if (value is SongSort) {
          ref.read(settingsProvider.notifier).setSongSort(value);
        } else if (value == 'listening') {
          ref.read(shellTabProvider.notifier).select(ShellTab.stats);
        } else if (value == 'settings') {
          await Navigator.of(
            context,
          ).push(MaterialPageRoute<void>(builder: (_) => const SettingsPage()));
        } else if (value == 'rescan') {
          final summary = await ref
              .read(scanControllerProvider.notifier)
              .rescan();
          if (summary != null && context.mounted) {
            showToast(
              context,
              'Library updated · ${summary.total} songs (${summary.added} new)',
            );
          }
        }
      },
      itemBuilder: (context) => [
        PopupMenuItem<Object>(
          value: 'listening',
          child: ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.headphones_rounded),
            title: const Text('Total listening time'),
            subtitle: Text(
              listened.toListeningTotal(),
              style: theme.textTheme.bodySmall?.copyWith(color: dim),
            ),
          ),
        ),
        PopupMenuItem<Object>(
          enabled: false,
          child: ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.timer_outlined),
            title: Text('Total library time', style: theme.textTheme.bodyLarge),
            subtitle: Text(
              '${libraryLength.toListeningTotal()} · ${songCountLabel(songs.length)}',
              style: theme.textTheme.bodySmall?.copyWith(color: dim),
            ),
          ),
        ),
        const PopupMenuDivider(),
        const PopupMenuItem<Object>(
          enabled: false,
          child: Text('Sort songs by'),
        ),
        for (final s in SongSort.values)
          CheckedPopupMenuItem<Object>(
            value: s,
            checked: s == sort,
            child: Text(s.label),
          ),
        const PopupMenuDivider(),
        const PopupMenuItem<Object>(
          value: 'rescan',
          child: ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.refresh_rounded),
            title: Text('Rescan library'),
          ),
        ),
        const PopupMenuItem<Object>(
          value: 'settings',
          child: ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.settings_rounded),
            title: Text('Settings'),
          ),
        ),
      ],
      child: const IgnorePointer(
        child: GlassIconButton(icon: Icons.tune_rounded, onPressed: _noop),
      ),
    );
  }

  static void _noop() {}
}

/// Shows permission / scanning / empty states until there is music to list.
class _LibraryGate extends ConsumerWidget {
  const _LibraryGate({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final songs = ref.watch(librarySongsProvider);
    final scan = ref.watch(scanControllerProvider);
    final controller = ref.read(scanControllerProvider.notifier);

    if (songs.isLoading && !songs.hasValue) {
      return const Center(child: CircularProgressIndicator());
    }
    final list = songs.value ?? const <Song>[];
    if (list.isNotEmpty) return child;

    if (scan.access == LibraryAccess.denied ||
        scan.access == LibraryAccess.permanentlyDenied) {
      return GlassMessage(
        icon: Icons.library_music_rounded,
        title: 'Allow access to your music',
        message: scan.access == LibraryAccess.permanentlyDenied
            ? 'Access was turned off. Enable "Music and audio" for PlaySir in system settings.'
            : 'PlaySir plays the audio files stored on this device. Nothing leaves your phone.',
        action: GlassButton(
          label: scan.access == LibraryAccess.permanentlyDenied
              ? 'Open settings'
              : 'Allow access',
          icon: Icons.lock_open_rounded,
          primary: true,
          onPressed: controller.requestAccessAndScan,
        ),
      );
    }
    if (scan.scanning || scan.access == LibraryAccess.unknown) {
      return GlassMessage(
        icon: Icons.manage_search_rounded,
        title: 'Scanning your music…',
        message: scan.total > 0
            ? 'Reading ${scan.done} of ${scan.total} files'
            : null,
        action: const SizedBox(width: 160, child: LinearProgressIndicator()),
      );
    }
    return GlassMessage(
      icon: Icons.music_off_rounded,
      title: 'No music found',
      message:
          scan.error ??
          'Copy MP3, FLAC, M4A, OGG, Opus or WAV files to your device, then rescan.',
      action: GlassButton(
        label: 'Rescan',
        icon: Icons.refresh_rounded,
        primary: true,
        onPressed: controller.rescan,
      ),
    );
  }
}

class _SongsTab extends ConsumerWidget {
  const _SongsTab();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final songs = ref.watch(sortedSongsProvider).value ?? const <Song>[];
    final playback = ref.read(playbackActionsProvider);
    final theme = Theme.of(context);
    return SongSelectionHost(
      songs: songs,
      barTop: 4,
      child: CustomScrollView(
        key: const PageStorageKey('songs'),
        slivers: [
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 10, 16, 6),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      songCountLabel(songs.length),
                      style: theme.textTheme.titleSmall?.copyWith(
                        color: theme.colorScheme.onSurface.withValues(
                          alpha: 0.7,
                        ),
                      ),
                    ),
                  ),
                  GlassButton(
                    label: 'Shuffle',
                    icon: Icons.shuffle_rounded,
                    height: 38,
                    onPressed: () => playback.shuffleSongs(songs),
                  ),
                  const SizedBox(width: 8),
                  GlassButton(
                    label: 'Play',
                    icon: Icons.play_arrow_rounded,
                    height: 38,
                    primary: true,
                    onPressed: () => playback.playSongs(songs),
                  ),
                ],
              ),
            ),
          ),
          SliverFixedExtentList(
            itemExtent: SongTile.height,
            delegate: SliverChildBuilderDelegate(
              (context, i) => SongTile(
                song: songs[i],
                onTap: () => playback.playSongs(songs, index: i),
              ),
              childCount: songs.length,
            ),
          ),
          SliverToBoxAdapter(
            child: SizedBox(height: shellBottomPadding(context)),
          ),
        ],
      ),
    );
  }
}

class _AlbumsTab extends ConsumerWidget {
  const _AlbumsTab();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final albums = ref.watch(albumsProvider);
    return GridView.builder(
      key: const PageStorageKey('albums'),
      padding: EdgeInsets.fromLTRB(16, 12, 16, shellBottomPadding(context)),
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 200,
        mainAxisSpacing: 14,
        crossAxisSpacing: 14,
        childAspectRatio: 0.76,
      ),
      itemCount: albums.length,
      itemBuilder: (context, i) => AlbumCard(album: albums[i]),
    );
  }
}

class AlbumCard extends StatelessWidget {
  const AlbumCard({super.key, required this.album, this.width});

  final Album album;
  final double? width;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return GlassPanel(
      blur: false,
      radius: 22,
      width: width,
      padding: const EdgeInsets.all(8),
      onTap: () => Navigator.of(
        context,
      ).push(MaterialPageRoute<void>(builder: (_) => AlbumPage(album: album))),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          LayoutBuilder(
            builder: (context, constraints) => Artwork(
              path: album.artPath,
              size: constraints.maxWidth,
              radius: 16,
              icon: Icons.album_rounded,
            ),
          ),
          const SizedBox(height: 8),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Text(
              album.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Text(
              album.artist,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurface.withValues(alpha: 0.6),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ArtistsTab extends ConsumerWidget {
  const _ArtistsTab();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final artists = ref.watch(artistsProvider);
    return ListView.builder(
      key: const PageStorageKey('artists'),
      padding: EdgeInsets.fromLTRB(0, 8, 0, shellBottomPadding(context)),
      itemExtent: 76,
      itemCount: artists.length,
      itemBuilder: (context, i) {
        final artist = artists[i];
        return _BrowseTile(
          leading: Artwork(
            path: artist.artPath,
            size: 54,
            circle: true,
            icon: Icons.person_rounded,
          ),
          title: artist.name,
          subtitle:
              '${artist.albumCount == 1 ? '1 album' : '${artist.albumCount} albums'} · ${songCountLabel(artist.songs.length)}',
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => ArtistPage(artist: artist)),
          ),
        );
      },
    );
  }
}

class _FoldersTab extends ConsumerWidget {
  const _FoldersTab();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final folders = ref.watch(foldersProvider);
    final scheme = Theme.of(context).colorScheme;
    return ListView.builder(
      key: const PageStorageKey('folders'),
      padding: EdgeInsets.fromLTRB(0, 8, 0, shellBottomPadding(context)),
      itemExtent: 76,
      itemCount: folders.length,
      itemBuilder: (context, i) {
        final folder = folders[i];
        return _BrowseTile(
          leading: GlassPanel(
            blur: false,
            radius: 16,
            width: 54,
            height: 54,
            child: Icon(Icons.folder_rounded, color: scheme.primary, size: 28),
          ),
          title: folder.name,
          subtitle: '${songCountLabel(folder.songs.length)} · ${folder.parent}',
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => FolderPage(folder: folder)),
          ),
          trailing: PopupMenuButton<String>(
            tooltip: 'Folder options',
            icon: const Icon(Icons.more_vert_rounded),
            onSelected: (_) => hideFolderWithUndo(context, ref, folder.path),
            itemBuilder: (_) => const [
              PopupMenuItem(
                value: 'hide',
                child: ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.visibility_off_outlined),
                  title: Text('Hide folder'),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _BrowseTile extends StatelessWidget {
  const _BrowseTile({
    required this.leading,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.trailing,
  });

  final Widget leading;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(18),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Row(
              children: [
                leading,
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyLarge?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurface.withValues(
                            alpha: 0.6,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                trailing ??
                    Icon(
                      Icons.chevron_right_rounded,
                      color: theme.colorScheme.onSurface.withValues(alpha: 0.4),
                    ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
