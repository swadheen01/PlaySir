import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/audio/audio_providers.dart';
import '../../../core/database/database_providers.dart';
import '../../../core/database/models.dart';
import '../../../core/theme/glass_theme.dart';
import '../../../core/utils/duration_format.dart';
import '../../../core/widgets/artwork.dart';
import '../library_providers.dart';
import 'song_actions_sheet.dart';
import 'song_selection.dart';

/// One row in any song list: art, title, artist · duration, heart, menu.
class SongTile extends ConsumerWidget {
  const SongTile({
    super.key,
    required this.song,
    required this.onTap,
    this.leadingNumber,
    this.trailingText,
    this.extraActions = const [],
    this.dragHandleIndex,
  });

  static const double height = 70;

  final Song song;
  final VoidCallback onTap;

  /// Shows a track/rank number instead of artwork.
  final int? leadingNumber;

  /// Replaces the duration in the subtitle (e.g. "12 plays").
  final String? trailingText;

  final List<SongMenuAction> extraActions;

  /// When set, a drag handle for [ReorderableListView] is shown.
  final int? dragHandleIndex;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final glass = GlassTheme.of(context);
    final isCurrent = ref.watch(currentSongIdProvider) == song.id;
    final isFavorite = ref.watch(
      favoriteIdsProvider.select((a) => a.value?.contains(song.id) ?? false),
    );
    final subtle = scheme.onSurface.withValues(alpha: 0.62);
    final selection = SongSelectionScope.maybeOf(context);
    final selecting = selection?.active ?? false;
    final selected = selection?.contains(song) ?? false;

    final subtitle = [
      song.displayArtist,
      trailingText ??
          (song.durationMs > 0 ? song.duration.toTimestamp() : null),
    ].whereType<String>().join('  ·  ');

    Widget leading;
    if (leadingNumber != null) {
      leading = SizedBox(
        width: 32,
        child: Text(
          '$leadingNumber',
          textAlign: TextAlign.center,
          style: theme.textTheme.titleSmall?.copyWith(color: subtle),
        ),
      );
    } else {
      leading = Artwork(path: song.artPath, size: 50, radius: 14);
    }
    if (selecting) {
      final box = leadingNumber != null ? 32.0 : 50.0;
      leading = Stack(
        alignment: Alignment.center,
        children: [
          leading,
          AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            width: box,
            height: box,
            decoration: BoxDecoration(
              color: selected
                  ? scheme.primary.withValues(alpha: 0.85)
                  : Colors.black.withValues(alpha: 0.35),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Icon(
              selected ? Icons.check_rounded : Icons.circle_outlined,
              color: Colors.white,
              size: selected ? 26 : 20,
            ),
          ),
        ],
      );
    } else if (isCurrent) {
      leading = Stack(
        alignment: Alignment.center,
        children: [
          leading,
          Container(
            width: leadingNumber != null ? 32 : 50,
            height: leadingNumber != null ? 32 : 50,
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.45),
              borderRadius: BorderRadius.circular(14),
            ),
            child: const Center(
              child: PlayingBars(size: 18, color: Colors.white),
            ),
          ),
        ],
      );
    }

    return SizedBox(
      height: height,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
        child: Material(
          color: selected
              ? scheme.primary.withValues(alpha: 0.16)
              : isCurrent
              ? glass.fill
              : Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
            side: selected
                ? BorderSide(color: scheme.primary.withValues(alpha: 0.5))
                : isCurrent
                ? BorderSide(color: glass.border)
                : BorderSide.none,
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            // In a selectable list: long-press starts selecting, taps then
            // add/remove songs. Elsewhere long-press opens the song menu.
            onTap: selecting ? () => selection!.toggle(song) : onTap,
            onLongPress: selection != null
                ? () => selection.toggle(song)
                : () => showSongActions(
                    context,
                    ref,
                    song,
                    extraActions: extraActions,
                  ),
            child: Padding(
              padding: const EdgeInsets.only(left: 8),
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
                          song.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodyLarge?.copyWith(
                            fontWeight: FontWeight.w600,
                            color: isCurrent ? scheme.primary : null,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: subtle,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (!selecting)
                    IconButton(
                      tooltip: isFavorite
                          ? 'Remove from favorites'
                          : 'Add to favorites',
                      visualDensity: VisualDensity.compact,
                      onPressed: () => ref
                          .read(favoriteIdsProvider.notifier)
                          .toggle(song.id),
                      icon: AnimatedSwitcher(
                        duration: const Duration(milliseconds: 220),
                        transitionBuilder: (child, anim) =>
                            ScaleTransition(scale: anim, child: child),
                        child: Icon(
                          isFavorite
                              ? Icons.favorite_rounded
                              : Icons.favorite_border_rounded,
                          key: ValueKey(isFavorite),
                          size: 22,
                          color: isFavorite ? scheme.primary : subtle,
                        ),
                      ),
                    ),
                  if (selecting)
                    const SizedBox(width: 12)
                  else if (dragHandleIndex != null)
                    ReorderableDragStartListener(
                      index: dragHandleIndex!,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        child: Icon(
                          Icons.drag_indicator_rounded,
                          color: subtle,
                        ),
                      ),
                    )
                  else
                    IconButton(
                      tooltip: 'More',
                      visualDensity: VisualDensity.compact,
                      onPressed: () => showSongActions(
                        context,
                        ref,
                        song,
                        extraActions: extraActions,
                      ),
                      icon: Icon(Icons.more_vert_rounded, color: subtle),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Animated equalizer bars marking the playing track. Freezes when paused.
class PlayingBars extends ConsumerStatefulWidget {
  const PlayingBars({super.key, this.size = 16, this.color});

  final double size;
  final Color? color;

  @override
  ConsumerState<PlayingBars> createState() => _PlayingBarsState();
}

class _PlayingBarsState extends ConsumerState<PlayingBars>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final playing = ref.watch(isPlayingProvider);
    if (playing && !_controller.isAnimating) {
      _controller.repeat(reverse: true);
    } else if (!playing && _controller.isAnimating) {
      _controller.stop();
    }
    final color = widget.color ?? Theme.of(context).colorScheme.primary;
    return SizedBox(
      width: widget.size,
      height: widget.size,
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, _) {
          final t = _controller.value;
          final heights = [
            0.35 + 0.65 * t,
            1.0 - 0.6 * t,
            0.5 + 0.5 * (t < 0.5 ? t * 2 : (1 - t) * 2),
          ];
          return Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              for (final h in heights)
                Container(
                  width: widget.size / 5,
                  height: widget.size * h,
                  decoration: BoxDecoration(
                    color: color,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}
