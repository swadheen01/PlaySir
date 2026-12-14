import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/database/database_providers.dart';
import '../../../core/database/models.dart';
import '../../../core/platform/native_bridge.dart';
import '../../../core/utils/duration_format.dart';
import '../../../core/widgets/artwork.dart';
import '../../../core/widgets/glass.dart';
import '../../../core/widgets/ui_helpers.dart';
import '../../player/playback_actions.dart';
import '../../playlists/add_to_playlist_sheet.dart';
import '../../ringtone/ringtone_cutter_page.dart';
import '../collection_pages.dart';
import '../library_providers.dart';
import '../song_file_actions.dart';
import '../tag_editor_page.dart';

/// Extra context-specific entry in the song menu (e.g. "Remove from playlist").
class SongMenuAction {
  const SongMenuAction({
    required this.icon,
    required this.label,
    required this.onSelected,
    this.destructive = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onSelected;
  final bool destructive;
}

Future<void> showSongActions(
  BuildContext context,
  WidgetRef ref,
  Song song, {
  List<SongMenuAction> extraActions = const [],
  bool allowNavigation = true,
}) async {
  final navigator = Navigator.of(context);
  final actions = ref.read(playbackActionsProvider);

  final selected = await showGlassSheet<_SongAction>(
    context,
    builder: (sheetContext) => _SongActionsSheet(
      song: song,
      extraActions: extraActions,
      allowNavigation: allowNavigation,
    ),
  );
  if (selected == null || !context.mounted) return;

  switch (selected) {
    case _SongAction.playNext:
      await actions.playNext([song]);
      if (context.mounted) showToast(context, 'Playing next');
    case _SongAction.addToQueue:
      await actions.addToQueue([song]);
      if (context.mounted) showToast(context, 'Added to queue');
    case _SongAction.addToPlaylist:
      await showAddToPlaylistSheet(context, ref, [song]);
    case _SongAction.favorite:
      await ref.read(favoriteIdsProvider.notifier).toggle(song.id);
    case _SongAction.goToAlbum:
      final album = ref
          .read(albumsProvider)
          .where((a) => a.key == albumKeyOf(song))
          .firstOrNull;
      if (album != null) {
        navigator.push(
          MaterialPageRoute<void>(builder: (_) => AlbumPage(album: album)),
        );
      }
    case _SongAction.goToArtist:
      final artist = ref
          .read(artistsProvider)
          .where((a) => a.name == song.displayArtist)
          .firstOrNull;
      if (artist != null) {
        navigator.push(
          MaterialPageRoute<void>(builder: (_) => ArtistPage(artist: artist)),
        );
      }
    case _SongAction.share:
      await shareSongFiles(context, [song]);
    case _SongAction.editTags:
      await navigator.push<bool>(
        MaterialPageRoute<bool>(builder: (_) => TagEditorPage(song: song)),
      );
    case _SongAction.cutRingtone:
      await navigator.push<void>(
        MaterialPageRoute<void>(builder: (_) => RingtoneCutterPage(song: song)),
      );
    case _SongAction.delete:
      await deleteSongsFromDevice(context, ref, [song]);
    case _SongAction.details:
      await _showDetails(context, song);
    case _SongAction.extra:
      break;
  }
}

enum _SongAction {
  playNext,
  addToQueue,
  addToPlaylist,
  favorite,
  goToAlbum,
  goToArtist,
  share,
  editTags,
  cutRingtone,
  delete,
  details,
  extra,
}

class _SongActionsSheet extends ConsumerWidget {
  const _SongActionsSheet({
    required this.song,
    required this.extraActions,
    required this.allowNavigation,
  });

  final Song song;
  final List<SongMenuAction> extraActions;
  final bool allowNavigation;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final isFavorite = ref.watch(
      favoriteIdsProvider.select((a) => a.value?.contains(song.id) ?? false),
    );

    Widget item(
      IconData icon,
      String label,
      _SongAction action, {
      Color? color,
    }) => ListTile(
      leading: Icon(icon, color: color),
      title: Text(label, style: color == null ? null : TextStyle(color: color)),
      onTap: () => Navigator.of(context).pop(action),
    );

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 4, 8, 12),
            child: Row(
              children: [
                Artwork(path: song.artPath, size: 60, radius: 16),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        song.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleMedium,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${song.displayArtist} · ${song.displayAlbum}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurface.withValues(
                            alpha: 0.65,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          item(Icons.playlist_play_rounded, 'Play next', _SongAction.playNext),
          item(
            Icons.queue_music_rounded,
            'Add to queue',
            _SongAction.addToQueue,
          ),
          item(
            Icons.playlist_add_rounded,
            'Add to playlist',
            _SongAction.addToPlaylist,
          ),
          item(
            isFavorite ? Icons.favorite_rounded : Icons.favorite_border_rounded,
            isFavorite ? 'Remove from favorites' : 'Add to favorites',
            _SongAction.favorite,
          ),
          if (allowNavigation) ...[
            item(Icons.album_rounded, 'Go to album', _SongAction.goToAlbum),
            item(Icons.person_rounded, 'Go to artist', _SongAction.goToArtist),
          ],
          for (final extra in extraActions)
            ListTile(
              leading: Icon(
                extra.icon,
                color: extra.destructive ? theme.colorScheme.error : null,
              ),
              title: Text(
                extra.label,
                style: extra.destructive
                    ? TextStyle(color: theme.colorScheme.error)
                    : null,
              ),
              onTap: () {
                Navigator.of(context).pop(_SongAction.extra);
                extra.onSelected();
              },
            ),
          item(Icons.share_rounded, 'Share', _SongAction.share),
          item(Icons.edit_note_rounded, 'Edit tags', _SongAction.editTags),
          if (NativeBridge.instance.isAndroid)
            item(
              Icons.content_cut_rounded,
              'Cut as ringtone',
              _SongAction.cutRingtone,
            ),
          item(Icons.info_outline_rounded, 'Details', _SongAction.details),
          item(
            Icons.delete_outline_rounded,
            'Delete from device',
            _SongAction.delete,
            color: theme.colorScheme.error,
          ),
        ],
      ),
    );
  }
}

Future<void> _showDetails(BuildContext context, Song song) {
  String size() {
    try {
      final bytes = File(song.path).lengthSync();
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    } catch (_) {
      return 'Unavailable';
    }
  }

  final rows = <(String, String)>[
    ('Title', song.title),
    ('Artist', song.displayArtist),
    ('Album', song.displayAlbum),
    if (song.genre != null) ('Genre', song.genre!),
    if (song.year != null) ('Year', '${song.year}'),
    ('Duration', song.durationMs > 0 ? song.duration.toTimestamp() : 'Unknown'),
    ('Format', song.extension),
    ('Size', size()),
    ('Plays', '${song.playCount}'),
    ('Listened', Duration(milliseconds: song.listenedMs).toListeningTotal()),
    ('Location', song.path),
  ];
  return showDialog<void>(
    context: context,
    useRootNavigator: true,
    builder: (context) => AlertDialog(
      title: const Text('Song details'),
      content: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final (label, value) in rows)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(label, style: Theme.of(context).textTheme.labelSmall),
                    SelectableText(
                      value,
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Close'),
        ),
      ],
    ),
  );
}
