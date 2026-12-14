import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/database/database_providers.dart';
import '../../core/database/models.dart';
import '../../core/utils/duration_format.dart';
import '../../core/widgets/glass.dart';
import '../../core/widgets/ui_helpers.dart';
import '../library/collection_pages.dart';
import '../library/widgets/song_actions_sheet.dart';
import '../library/widgets/song_tile.dart';
import '../player/playback_actions.dart';
import 'playlists_screen.dart';
import 'song_picker_page.dart';

/// A user playlist: play, shuffle, add songs, drag to reorder, swipe to remove.
class PlaylistDetailPage extends ConsumerStatefulWidget {
  const PlaylistDetailPage({super.key, required this.playlistId});

  final int playlistId;

  @override
  ConsumerState<PlaylistDetailPage> createState() => _PlaylistDetailPageState();
}

class _PlaylistDetailPageState extends ConsumerState<PlaylistDetailPage> {
  List<Song>? _songs;

  Future<void> _remove(Song song) async {
    setState(
      () => _songs = List.of(_songs!)..removeWhere((s) => s.id == song.id),
    );
    await ref
        .read(playlistRepositoryProvider)
        .removeSong(widget.playlistId, song.id);
    ref.read(playlistsRevisionProvider.notifier).bump();
    if (mounted) showToast(context, 'Removed from playlist');
  }

  Future<void> _reorder(int oldIndex, int newIndex) async {
    final list = List<Song>.of(_songs!);
    list.insert(newIndex, list.removeAt(oldIndex));
    setState(() => _songs = list);
    await ref
        .read(playlistRepositoryProvider)
        .reorder(widget.playlistId, list.map((s) => s.id).toList());
    ref.read(playlistsRevisionProvider.notifier).bump();
  }

  Future<void> _addSongs() async {
    final existing = (_songs ?? const <Song>[]).map((s) => s.id).toSet();
    final ids = await Navigator.of(context).push<List<int>>(
      MaterialPageRoute(builder: (_) => SongPickerPage(excludeIds: existing)),
    );
    if (ids == null || ids.isEmpty) return;
    await ref.read(playlistRepositoryProvider).addSongs(widget.playlistId, ids);
    ref.read(playlistsRevisionProvider.notifier).bump();
    if (mounted) showToast(context, 'Added ${songCountLabel(ids.length)}');
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(playlistSongsProvider(widget.playlistId), (_, next) {
      final value = next.value;
      if (value != null) setState(() => _songs = value);
    });
    final asyncSongs = ref.watch(playlistSongsProvider(widget.playlistId));
    _songs ??= asyncSongs.value;
    final playlist = (ref.watch(playlistsProvider).value ?? const <Playlist>[])
        .where((p) => p.id == widget.playlistId)
        .firstOrNull;
    final songs = _songs;
    final playback = ref.read(playbackActionsProvider);

    if (playlist == null || songs == null) {
      return const GlassPage(body: Center(child: CircularProgressIndicator()));
    }
    final total = songs.fold(Duration.zero, (sum, s) => sum + s.duration);

    return GlassPage(
      body: CustomScrollView(
        slivers: [
          SliverToBoxAdapter(
            child: CollectionHeader(
              title: playlist.name,
              subtitle:
                  '${songCountLabel(songs.length)} · ${total.toListeningTotal()}',
              songs: songs,
              artPath: playlist.artPath,
              placeholderIcon: Icons.queue_music_rounded,
              actions: [
                GlassIconButton(
                  icon: Icons.playlist_add_rounded,
                  tooltip: 'Add songs',
                  onPressed: _addSongs,
                ),
                const SizedBox(width: 4),
                PlaylistMenuButton(
                  playlist: playlist,
                  onDeleted: () => Navigator.of(context).maybePop(),
                ),
              ],
            ),
          ),
          if (songs.isEmpty)
            SliverToBoxAdapter(
              child: GlassMessage(
                icon: Icons.library_add_rounded,
                title: 'This playlist is empty',
                message: 'Add songs here, or from any song menu.',
                action: GlassButton(
                  label: 'Add songs',
                  icon: Icons.add_rounded,
                  primary: true,
                  onPressed: _addSongs,
                ),
              ),
            )
          else ...[
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 4),
                child: Text(
                  'Drag the handle to reorder · swipe left to remove',
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: Theme.of(
                      context,
                    ).colorScheme.onSurface.withValues(alpha: 0.55),
                  ),
                ),
              ),
            ),
            SliverReorderableList(
              itemCount: songs.length,
              itemExtent: SongTile.height,
              onReorderItem: _reorder,
              itemBuilder: (context, i) {
                final song = songs[i];
                return Dismissible(
                  key: ValueKey(song.id),
                  direction: DismissDirection.endToStart,
                  background: Container(
                    alignment: Alignment.centerRight,
                    padding: const EdgeInsets.only(right: 28),
                    child: Icon(
                      Icons.delete_outline_rounded,
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                  onDismissed: (_) => _remove(song),
                  child: SongTile(
                    song: song,
                    dragHandleIndex: i,
                    onTap: () => playback.playSongs(songs, index: i),
                    extraActions: [
                      SongMenuAction(
                        icon: Icons.playlist_remove_rounded,
                        label: 'Remove from playlist',
                        destructive: true,
                        onSelected: () => _remove(song),
                      ),
                    ],
                  ),
                );
              },
            ),
          ],
          SliverToBoxAdapter(
            child: SizedBox(height: shellBottomPadding(context)),
          ),
        ],
      ),
    );
  }
}
