import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio/just_audio.dart';

import '../../../core/audio/audio_providers.dart';
import '../../../core/audio/playsir_audio_handler.dart';
import '../../../core/database/database_providers.dart';
import '../../../core/theme/glass_theme.dart';
import '../../../core/utils/duration_format.dart';
import '../../library/library_providers.dart';

/// Thin seek bar with elapsed / total timestamps. Dragging is local until
/// release, so the thumb never fights incoming position updates.
class SeekBar extends ConsumerStatefulWidget {
  const SeekBar({super.key, this.showSlider = true});

  /// False when the round seek ring around the disc does the seeking; only the
  /// timestamps are shown then.
  final bool showSlider;

  @override
  ConsumerState<SeekBar> createState() => _SeekBarState();
}

class _SeekBarState extends ConsumerState<SeekBar> {
  double? _dragValue;

  @override
  Widget build(BuildContext context) {
    final data = ref.watch(positionDataProvider).value ?? PositionData.zero;
    final handler = ref.read(audioHandlerProvider);
    final theme = Theme.of(context);
    final maxMs = max(data.duration.inMilliseconds.toDouble(), 1.0);
    final value = (_dragValue ?? data.position.inMilliseconds.toDouble()).clamp(
      0.0,
      maxMs,
    );
    final shown = Duration(milliseconds: value.round());
    final style = theme.textTheme.labelSmall?.copyWith(
      color: theme.colorScheme.onSurface.withValues(alpha: 0.7),
      fontFeatures: const [FontFeature.tabularFigures()],
    );

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (widget.showSlider)
          SizedBox(
            height: 28,
            child: Slider(
              value: value,
              max: maxMs,
              onChanged: data.duration == Duration.zero
                  ? null
                  : (v) => setState(() => _dragValue = v),
              onChangeEnd: (v) {
                handler.seek(Duration(milliseconds: v.round()));
                setState(() => _dragValue = null);
              },
            ),
          ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            children: [
              Text(shown.toTimestamp(), style: style),
              const Spacer(),
              const ABRepeatButton(),
              const Spacer(),
              Text(data.duration.toTimestamp(), style: style),
            ],
          ),
        ),
      ],
    );
  }
}

/// A-B repeat: tap to mark A, tap again to mark B (the part loops), tap a
/// third time to stop.
class ABRepeatButton extends ConsumerWidget {
  const ABRepeatButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ab = ref.watch(abRepeatProvider).value ?? ABRepeat.off;
    final handler = ref.read(audioHandlerProvider);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final active = ab.a != null;

    final label = ab.isLooping
        ? 'A-B  ${ab.a!.toTimestamp()}–${ab.b!.toTimestamp()}'
        : ab.isWaitingForB
        ? 'A ${ab.a!.toTimestamp()} · tap for B'
        : 'A-B';
    final tooltip = ab.isLooping
        ? 'Stop A-B repeat'
        : ab.isWaitingForB
        ? 'Set end point B'
        : 'Set start point A';

    return Tooltip(
      message: tooltip,
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () {
          HapticFeedback.selectionClick();
          handler.cycleABRepeat();
        },
        onLongPress: active ? handler.clearABRepeat : null,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          decoration: ShapeDecoration(
            shape: StadiumBorder(
              side: BorderSide(
                color: active
                    ? scheme.primary
                    : scheme.onSurface.withValues(alpha: 0.25),
              ),
            ),
            color: active ? scheme.primary.withValues(alpha: 0.18) : null,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.repeat_on_rounded,
                size: 14,
                color: active
                    ? scheme.primary
                    : scheme.onSurface.withValues(alpha: 0.7),
              ),
              const SizedBox(width: 4),
              Text(
                label,
                style: theme.textTheme.labelSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: active
                      ? scheme.primary
                      : scheme.onSurface.withValues(alpha: 0.75),
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Big frosted play / pause pill (the highlighted control in the reference
/// designs).
class PlayPauseButton extends ConsumerWidget {
  const PlayPauseButton({
    super.key,
    this.width = 84,
    this.height = 64,
    this.iconSize = 38,
  });

  final double width;
  final double height;
  final double iconSize;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final playing = ref.watch(isPlayingProvider);
    final handler = ref.read(audioHandlerProvider);
    final scheme = Theme.of(context).colorScheme;
    final glass = GlassTheme.of(context);
    return Tooltip(
      message: playing ? 'Pause' : 'Play',
      child: Material(
        color: Colors.transparent,
        shape: const StadiumBorder(),
        clipBehavior: Clip.antiAlias,
        child: Ink(
          width: width,
          height: height,
          decoration: ShapeDecoration(
            shape: StadiumBorder(side: BorderSide(color: glass.highlight)),
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                scheme.primary.withValues(alpha: 0.85),
                scheme.primary.withValues(alpha: 0.55),
              ],
            ),
            shadows: [
              BoxShadow(
                color: scheme.primary.withValues(alpha: 0.45),
                blurRadius: 24,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: InkWell(
            onTap: playing ? handler.pause : handler.play,
            child: Center(
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 200),
                transitionBuilder: (child, anim) =>
                    ScaleTransition(scale: anim, child: child),
                child: Icon(
                  playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                  key: ValueKey(playing),
                  size: iconSize,
                  color: scheme.onPrimary,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Shuffle · Previous · Play/Pause · Next · Repeat.
class TransportControls extends ConsumerWidget {
  const TransportControls({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final handler = ref.read(audioHandlerProvider);
    final shuffle = ref.watch(shuffleEnabledProvider).value ?? false;
    final loop = ref.watch(loopModeProvider).value ?? LoopMode.off;
    final scheme = Theme.of(context).colorScheme;
    final idle = scheme.onSurface.withValues(alpha: 0.75);

    Widget toggle({
      required IconData icon,
      required bool active,
      required String tooltip,
      required VoidCallback onPressed,
    }) => IconButton(
      tooltip: tooltip,
      onPressed: onPressed,
      icon: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: active ? scheme.primary : idle),
          const SizedBox(height: 3),
          AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            width: 4,
            height: 4,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: active ? scheme.primary : Colors.transparent,
            ),
          ),
        ],
      ),
    );

    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        toggle(
          icon: Icons.shuffle_rounded,
          active: shuffle,
          tooltip: shuffle ? 'Shuffle on' : 'Shuffle off',
          onPressed: handler.toggleShuffle,
        ),
        IconButton(
          tooltip: 'Previous',
          iconSize: 38,
          onPressed: handler.skipToPrevious,
          icon: Icon(Icons.skip_previous_rounded, color: scheme.onSurface),
        ),
        const PlayPauseButton(),
        IconButton(
          tooltip: 'Next',
          iconSize: 38,
          onPressed: handler.skipToNext,
          icon: Icon(Icons.skip_next_rounded, color: scheme.onSurface),
        ),
        toggle(
          icon: loop == LoopMode.one
              ? Icons.repeat_one_rounded
              : Icons.repeat_rounded,
          active: loop != LoopMode.off,
          tooltip: switch (loop) {
            LoopMode.off => 'Repeat off',
            LoopMode.all => 'Repeat all',
            LoopMode.one => 'Repeat one',
          },
          onPressed: handler.cycleRepeatMode,
        ),
      ],
    );
  }
}

/// Heart toggle for the current track.
class CurrentFavoriteButton extends ConsumerWidget {
  const CurrentFavoriteButton({super.key, this.size = 26});

  final double size;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final songId = ref.watch(currentSongIdProvider);
    final isFavorite = ref.watch(
      favoriteIdsProvider.select(
        (a) => songId != null && (a.value?.contains(songId) ?? false),
      ),
    );
    final scheme = Theme.of(context).colorScheme;
    return IconButton(
      tooltip: isFavorite ? 'Remove from favorites' : 'Add to favorites',
      onPressed: songId == null
          ? null
          : () => ref.read(favoriteIdsProvider.notifier).toggle(songId),
      icon: AnimatedSwitcher(
        duration: const Duration(milliseconds: 250),
        transitionBuilder: (child, anim) =>
            ScaleTransition(scale: anim, child: child),
        child: Icon(
          isFavorite ? Icons.favorite_rounded : Icons.favorite_border_rounded,
          key: ValueKey(isFavorite),
          size: size,
          color: isFavorite
              ? scheme.primary
              : scheme.onSurface.withValues(alpha: 0.8),
        ),
      ),
    );
  }
}

/// Decorative waveform that fills as the track plays (mini-player). The bar
/// shape is derived from the track id so each song has its own silhouette.
class WaveformProgress extends ConsumerWidget {
  const WaveformProgress({super.key, required this.seed, this.height = 18});

  final String seed;
  final double height;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(positionDataProvider).value ?? PositionData.zero;
    final total = data.duration.inMilliseconds;
    final progress = total == 0
        ? 0.0
        : (data.position.inMilliseconds / total).clamp(0.0, 1.0);
    final scheme = Theme.of(context).colorScheme;
    return SizedBox(
      height: height,
      child: CustomPaint(
        painter: _WaveformPainter(
          seed: seed.hashCode,
          progress: progress,
          played: scheme.primary,
          remaining: scheme.onSurface.withValues(alpha: 0.22),
        ),
        size: Size.infinite,
      ),
    );
  }
}

class _WaveformPainter extends CustomPainter {
  _WaveformPainter({
    required this.seed,
    required this.progress,
    required this.played,
    required this.remaining,
  });

  final int seed;
  final double progress;
  final Color played;
  final Color remaining;

  @override
  void paint(Canvas canvas, Size size) {
    const barWidth = 2.6;
    const gap = 2.2;
    final count = (size.width / (barWidth + gap)).floor();
    if (count <= 0) return;
    final random = Random(seed);
    final playedPaint = Paint()..color = played;
    final remainingPaint = Paint()..color = remaining;
    for (var i = 0; i < count; i++) {
      // Smooth-ish envelope: a sine swell plus per-bar randomness.
      final envelope = 0.45 + 0.35 * sin(i / count * pi * 3 + seed % 7);
      final h =
          size.height *
          (0.2 + 0.8 * (envelope * 0.6 + random.nextDouble() * 0.4));
      final x = i * (barWidth + gap);
      final rect = RRect.fromRectAndRadius(
        Rect.fromLTWH(x, (size.height - h) / 2, barWidth, h),
        const Radius.circular(2),
      );
      canvas.drawRRect(
        rect,
        (i / count) <= progress ? playedPaint : remainingPaint,
      );
    }
  }

  @override
  bool shouldRepaint(_WaveformPainter old) =>
      old.progress != progress ||
      old.seed != seed ||
      old.played != played ||
      old.remaining != remaining;
}
