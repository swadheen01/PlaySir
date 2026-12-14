import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/audio/audio_providers.dart';
import '../../../core/audio/media_item_x.dart';
import '../../../core/database/models.dart';
import '../../../core/theme/glass_theme.dart';
import '../../../core/utils/duration_format.dart';
import '../../../core/widgets/artwork.dart';
import '../../../core/widgets/glass.dart';
import '../../library/library_providers.dart';
import '../../library/widgets/song_tile.dart';
import '../../playlists/add_to_playlist_sheet.dart';

Future<void> showQueueSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    barrierColor: Colors.black.withValues(alpha: 0.35),
    builder: (context) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.72,
      minChildSize: 0.4,
      maxChildSize: 0.95,
      builder: (context, controller) => GlassSheet(
        expand: true,
        child: QueueSheet(scrollController: controller),
      ),
    ),
  );
}

class QueueSheet extends ConsumerStatefulWidget {
  const QueueSheet({super.key, required this.scrollController});

  final ScrollController scrollController;

  @override
  ConsumerState<QueueSheet> createState() => _QueueSheetState();
}

class _QueueSheetState extends ConsumerState<QueueSheet> {
  static const double _itemExtent = 64;

  /// Local copy so reorders / removals show instantly; replaced whenever the
  /// engine publishes the real queue.
  List<MediaItem> _items = const [];
  bool _scrolledToCurrent = false;

  @override
  void initState() {
    super.initState();
    _items = ref.read(queueProvider).value ?? const [];
  }

  void _scrollToCurrent(int? current) {
    if (_scrolledToCurrent || current == null) return;
    _scrolledToCurrent = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final controller = widget.scrollController;
      if (!controller.hasClients) return;
      final target = (current * _itemExtent - _itemExtent).clamp(
        0.0,
        controller.position.maxScrollExtent,
      );
      controller.jumpTo(target);
    });
  }

  Future<void> _saveAsPlaylist() async {
    final byId = ref.read(songsByIdProvider);
    final songs = _items
        .map((m) => m.songId == null ? null : byId[m.songId])
        .whereType<Song>()
        .toList();
    await showAddToPlaylistSheet(context, ref, songs);
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(queueProvider, (_, next) {
      final value = next.value;
      if (value != null) setState(() => _items = value);
    });
    final handler = ref.read(audioHandlerProvider);
    final current = ref.watch(currentQueuePositionProvider);
    final theme = Theme.of(context);
    final glass = GlassTheme.of(context);
    _scrollToCurrent(current);

    final remaining = current == null
        ? Duration.zero
        : _items
              .skip(current + 1)
              .fold(
                Duration.zero,
                (sum, m) => sum + (m.duration ?? Duration.zero),
              );

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 12, 8),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Queue', style: theme.textTheme.titleLarge),
                    Text(
                      '${_items.length} songs · ${remaining.toListeningTotal()} left',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurface.withValues(
                          alpha: 0.65,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              TextButton.icon(
                onPressed: _items.isEmpty ? null : _saveAsPlaylist,
                icon: const Icon(Icons.playlist_add_rounded),
                label: const Text('Save'),
              ),
            ],
          ),
        ),
        Expanded(
          child: _items.isEmpty
              ? const GlassMessage(
                  icon: Icons.queue_music_rounded,
                  title: 'Queue is empty',
                  message: 'Play a song or use "Add to queue".',
                )
              : ReorderableListView.builder(
                  scrollController: widget.scrollController,
                  buildDefaultDragHandles: false,
                  itemExtent: _itemExtent,
                  padding: const EdgeInsets.only(bottom: 24),
                  itemCount: _items.length,
                  proxyDecorator: (child, index, animation) => Material(
                    color: Color.alphaBlend(glass.fillStrong, glass.background),
                    borderRadius: BorderRadius.circular(18),
                    elevation: 6,
                    child: child,
                  ),
                  onReorderItem: (oldIndex, newIndex) {
                    setState(() {
                      final list = List<MediaItem>.of(_items);
                      list.insert(newIndex, list.removeAt(oldIndex));
                      _items = list;
                    });
                    handler.moveQueueItem(oldIndex, newIndex);
                  },
                  itemBuilder: (context, i) {
                    final item = _items[i];
                    final isCurrent = i == current;
                    return Dismissible(
                      key: ObjectKey(item),
                      direction: DismissDirection.endToStart,
                      background: Container(
                        alignment: Alignment.centerRight,
                        padding: const EdgeInsets.only(right: 24),
                        color: theme.colorScheme.error.withValues(alpha: 0.25),
                        child: Icon(
                          Icons.delete_outline_rounded,
                          color: theme.colorScheme.error,
                        ),
                      ),
                      onDismissed: (_) {
                        setState(() => _items = List.of(_items)..removeAt(i));
                        handler.removeQueueItemAt(i);
                      },
                      child: _QueueTile(
                        item: item,
                        index: i,
                        isCurrent: isCurrent,
                        isPast: current != null && i < current,
                        onTap: () {
                          handler.skipToQueueItem(i);
                          handler.play();
                        },
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }
}

class _QueueTile extends StatelessWidget {
  const _QueueTile({
    required this.item,
    required this.index,
    required this.isCurrent,
    required this.isPast,
    required this.onTap,
  });

  final MediaItem item;
  final int index;
  final bool isCurrent;
  final bool isPast;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final glass = GlassTheme.of(context);
    final artPath = item.artUri?.scheme == 'file'
        ? item.artUri!.toFilePath()
        : null;
    return Opacity(
      opacity: isPast ? 0.5 : 1,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
        child: Material(
          color: isCurrent ? glass.fill : Colors.transparent,
          borderRadius: BorderRadius.circular(16),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: Row(
              children: [
                const SizedBox(width: 8),
                Stack(
                  alignment: Alignment.center,
                  children: [
                    Artwork(path: artPath, size: 44, radius: 12),
                    if (isCurrent)
                      Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.45),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: const Center(
                          child: PlayingBars(size: 16, color: Colors.white),
                        ),
                      ),
                  ],
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        item.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                          color: isCurrent ? scheme.primary : null,
                        ),
                      ),
                      Text(
                        item.artist ?? Song.unknownArtist,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: scheme.onSurface.withValues(alpha: 0.6),
                        ),
                      ),
                    ],
                  ),
                ),
                ReorderableDragStartListener(
                  index: index,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 12,
                    ),
                    child: Icon(
                      Icons.drag_handle_rounded,
                      color: scheme.onSurface.withValues(alpha: 0.5),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
