import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/shell_navigation.dart';
import '../../../core/database/models.dart';
import '../../../core/widgets/glass.dart';
import '../../../core/widgets/ui_helpers.dart';
import '../../player/playback_actions.dart';
import '../../playlists/add_to_playlist_sheet.dart';
import '../song_file_actions.dart';

/// Songs picked in multi-select mode.
class SongSelection extends ChangeNotifier {
  final Set<int> _ids = {};

  bool get active => _ids.isNotEmpty;
  int get count => _ids.length;
  bool contains(Song song) => _ids.contains(song.id);

  void toggle(Song song) {
    if (!_ids.remove(song.id)) {
      HapticFeedback.selectionClick();
      _ids.add(song.id);
    }
    notifyListeners();
  }

  void selectAll(Iterable<Song> songs) {
    _ids.addAll(songs.map((s) => s.id));
    notifyListeners();
  }

  void clear() {
    if (_ids.isEmpty) return;
    _ids.clear();
    notifyListeners();
  }

  /// The selected songs, in the list's order.
  List<Song> pick(List<Song> songs) => [
    for (final s in songs)
      if (_ids.contains(s.id)) s,
  ];
}

/// Makes [SongSelection] available to the song tiles below it.
class SongSelectionScope extends InheritedNotifier<SongSelection> {
  const SongSelectionScope({
    super.key,
    required SongSelection selection,
    required super.child,
  }) : super(notifier: selection);

  static SongSelection? maybeOf(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<SongSelectionScope>()
      ?.notifier;
}

/// Wraps a song list: long-press a song to start selecting, then act on all
/// selected songs from the bar that appears at the top.
class SongSelectionHost extends ConsumerStatefulWidget {
  const SongSelectionHost({
    super.key,
    required this.songs,
    required this.child,
    this.barTop = 0,
  });

  /// Every song in the list (for "select all" and ordering).
  final List<Song> songs;
  final Widget child;

  /// Distance of the action bar from the top of this widget.
  final double barTop;

  @override
  ConsumerState<SongSelectionHost> createState() => _SongSelectionHostState();
}

class _SongSelectionHostState extends ConsumerState<SongSelectionHost> {
  final SongSelection _selection = SongSelection();

  @override
  void initState() {
    super.initState();
    ShellBackHandlers.add(_onBack);
  }

  @override
  void dispose() {
    ShellBackHandlers.remove(_onBack);
    _selection.dispose();
    super.dispose();
  }

  /// Back leaves selection mode, but only on the page that is showing.
  bool _onBack() {
    if (!_selection.active) return false;
    if (!(ModalRoute.of(context)?.isCurrent ?? true)) return false;
    // Hidden tabs keep their pages alive with tickers off; skip those.
    if (!TickerMode.valuesOf(context).enabled) return false;
    _selection.clear();
    return true;
  }

  @override
  Widget build(BuildContext context) {
    return SongSelectionScope(
      selection: _selection,
      child: Stack(
        children: [
          Positioned.fill(child: widget.child),
          Positioned(
            left: 12,
            right: 12,
            top: widget.barTop,
            child: ListenableBuilder(
              listenable: _selection,
              builder: (context, _) => AnimatedSwitcher(
                duration: const Duration(milliseconds: 220),
                transitionBuilder: (child, anim) => SizeTransition(
                  sizeFactor: anim,
                  alignment: Alignment.topCenter,
                  child: FadeTransition(opacity: anim, child: child),
                ),
                child: _selection.active
                    ? _SelectionBar(
                        key: const ValueKey('bar'),
                        selection: _selection,
                        songs: widget.songs,
                      )
                    : const SizedBox(
                        width: double.infinity,
                        key: ValueKey('none'),
                      ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SelectionBar extends ConsumerWidget {
  const _SelectionBar({
    super.key,
    required this.selection,
    required this.songs,
  });

  final SongSelection selection;
  final List<Song> songs;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final playback = ref.read(playbackActionsProvider);
    final allSelected = selection.count >= songs.length;
    List<Song> picked() => selection.pick(songs);

    Future<void> run(
      Future<void> Function(List<Song> songs) action, {
      String? toast,
      bool clear = true,
    }) async {
      final list = picked();
      if (list.isEmpty) return;
      await action(list);
      if (toast != null && context.mounted) showToast(context, toast);
      if (clear) selection.clear();
    }

    Widget action(
      IconData icon,
      String label,
      VoidCallback onTap, {
      Color? color,
    }) => Expanded(
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 22, color: color),
              const SizedBox(height: 2),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelSmall?.copyWith(color: color),
              ),
            ],
          ),
        ),
      ),
    );

    return GlassPanel(
      radius: 24,
      strong: true,
      padding: const EdgeInsets.fromLTRB(6, 4, 6, 6),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              IconButton(
                tooltip: 'Cancel',
                onPressed: selection.clear,
                icon: const Icon(Icons.close_rounded),
              ),
              Expanded(
                child: Text(
                  '${selection.count} selected',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              TextButton.icon(
                onPressed: allSelected
                    ? selection.clear
                    : () => selection.selectAll(songs),
                icon: Icon(
                  allSelected
                      ? Icons.deselect_rounded
                      : Icons.select_all_rounded,
                ),
                label: Text(allSelected ? 'None' : 'All'),
              ),
            ],
          ),
          Row(
            children: [
              action(
                Icons.play_arrow_rounded,
                'Play',
                () => run(playback.playSongs),
              ),
              action(
                Icons.playlist_play_rounded,
                'Play next',
                () => run(playback.playNext, toast: 'Playing next'),
              ),
              action(
                Icons.queue_music_rounded,
                'Queue',
                () => run(playback.addToQueue, toast: 'Added to queue'),
              ),
              action(
                Icons.playlist_add_rounded,
                'Playlist',
                () => run((list) => showAddToPlaylistSheet(context, ref, list)),
              ),
              action(
                Icons.share_rounded,
                'Share',
                () =>
                    run((list) => shareSongFiles(context, list), clear: false),
              ),
              action(
                Icons.delete_outline_rounded,
                'Delete',
                () => run((list) => deleteSongsFromDevice(context, ref, list)),
                color: theme.colorScheme.error,
              ),
            ],
          ),
        ],
      ),
    );
  }
}
