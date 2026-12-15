import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/audio/audio_providers.dart';
import '../../core/audio/playsir_audio_handler.dart';
import '../../core/settings/app_settings.dart';
import '../../core/theme/theme_providers.dart';
import '../../core/widgets/artwork.dart';
import '../../core/widgets/glass.dart';
import 'now_playing_screen.dart';
import 'widgets/player_controls.dart';

const String nowPlayingArtHeroTag = 'now-playing-art';

/// Whether the mini-player is tucked away into a small round button.
/// Remembered across app starts.
class MiniPlayerCollapsed extends Notifier<bool> {
  static const _key = 'ui.miniPlayerCollapsed';

  @override
  bool build() => ref.read(sharedPreferencesProvider).getBool(_key) ?? false;

  void set(bool collapsed) {
    if (collapsed == state) return;
    HapticFeedback.selectionClick();
    state = collapsed;
    ref.read(sharedPreferencesProvider).setBool(_key, collapsed);
  }
}

final miniPlayerCollapsedProvider = NotifierProvider<MiniPlayerCollapsed, bool>(
  MiniPlayerCollapsed.new,
);

/// Frosted mini-player floating above the navigation bar.
/// Tap or swipe up to expand; swipe sideways to change track; swipe down (or
/// the arrow) to tuck it into a small round button.
class MiniPlayer extends ConsumerWidget {
  const MiniPlayer({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final item = ref.watch(currentMediaItemProvider).value;
    final collapsed = ref.watch(miniPlayerCollapsedProvider);

    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 280),
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeInCubic,
      transitionBuilder: (child, animation) => FadeTransition(
        opacity: animation,
        child: ScaleTransition(
          scale: Tween(begin: 0.85, end: 1.0).animate(animation),
          alignment: Alignment.bottomRight,
          child: child,
        ),
      ),
      layoutBuilder: (current, previous) => Stack(
        alignment: Alignment.bottomRight,
        children: [...previous, ?current],
      ),
      child: item == null
          ? const SizedBox(key: ValueKey('none'), width: double.infinity)
          : collapsed
          ? const _MiniBubble(key: ValueKey('bubble'))
          : const _MiniBar(key: ValueKey('bar')),
    );
  }
}

/// The full mini-player bar.
class _MiniBar extends ConsumerWidget {
  const _MiniBar({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final item = ref.watch(currentMediaItemProvider).value;
    if (item == null) return const SizedBox.shrink();
    final artPath = ref.watch(currentArtPathProvider);
    final handler = ref.read(audioHandlerProvider);
    final theme = Theme.of(context);
    void collapse() => ref.read(miniPlayerCollapsedProvider.notifier).set(true);

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: GestureDetector(
        onVerticalDragEnd: (d) {
          final v = d.primaryVelocity ?? 0;
          if (v < -200) openNowPlaying(context);
          if (v > 200) collapse();
        },
        onHorizontalDragEnd: (d) {
          final v = d.primaryVelocity ?? 0;
          if (v < -300) handler.skipToNext();
          if (v > 300) handler.skipToPrevious();
        },
        child: GlassPanel(
          radius: 30,
          height: 72,
          strong: true,
          onTap: () => openNowPlaying(context),
          padding: const EdgeInsets.fromLTRB(10, 8, 2, 8),
          child: Row(
            children: [
              Hero(
                tag: nowPlayingArtHeroTag,
                child: Artwork(path: artPath, size: 52, circle: true),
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
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      item.artist ?? '',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurface.withValues(
                          alpha: 0.65,
                        ),
                      ),
                    ),
                    const SizedBox(height: 5),
                    WaveformProgress(seed: item.id, height: 14),
                  ],
                ),
              ),
              const SizedBox(width: 4),
              const CurrentFavoriteButton(size: 22),
              const PlayPauseButton(width: 52, height: 44, iconSize: 26),
              IconButton(
                tooltip: 'Next',
                visualDensity: VisualDensity.compact,
                onPressed: handler.skipToNext,
                icon: const Icon(Icons.skip_next_rounded),
              ),
              SizedBox(
                width: 30,
                child: IconButton(
                  tooltip: 'Hide player',
                  padding: EdgeInsets.zero,
                  visualDensity: VisualDensity.compact,
                  onPressed: collapse,
                  icon: Icon(
                    Icons.keyboard_arrow_down_rounded,
                    color: theme.colorScheme.onSurface.withValues(alpha: 0.6),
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

/// The tucked-away player: a small round cover with a progress ring.
/// Tap to bring the bar back, swipe up for Now Playing, long-press to
/// play / pause.
class _MiniBubble extends ConsumerWidget {
  const _MiniBubble({super.key});

  static const double _size = 58;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final artPath = ref.watch(currentArtPathProvider);
    final playing = ref.watch(isPlayingProvider);
    final handler = ref.read(audioHandlerProvider);
    final scheme = Theme.of(context).colorScheme;

    return Padding(
      padding: const EdgeInsets.only(bottom: 8, right: 4),
      child: Semantics(
        button: true,
        label: 'Show player',
        child: GestureDetector(
          onTap: () =>
              ref.read(miniPlayerCollapsedProvider.notifier).set(false),
          onLongPress: () {
            HapticFeedback.mediumImpact();
            playing ? handler.pause() : handler.play();
          },
          onVerticalDragEnd: (d) {
            if ((d.primaryVelocity ?? 0) < -200) openNowPlaying(context);
          },
          child: SizedBox.square(
            dimension: _size,
            child: Stack(
              alignment: Alignment.center,
              children: [
                // Soft glow so the bubble reads as a floating control.
                DecoratedBox(
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    boxShadow: [
                      BoxShadow(
                        color: scheme.primary.withValues(alpha: 0.35),
                        blurRadius: 18,
                      ),
                    ],
                  ),
                  child: const SizedBox.square(dimension: _size),
                ),
                Hero(
                  tag: nowPlayingArtHeroTag,
                  child: Artwork(path: artPath, size: _size - 8, circle: true),
                ),
                const Positioned.fill(child: _BubbleProgress()),
                if (!playing)
                  Container(
                    width: 24,
                    height: 24,
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.45),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.play_arrow_rounded,
                      size: 16,
                      color: Colors.white,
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

class _BubbleProgress extends ConsumerWidget {
  const _BubbleProgress();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(positionDataProvider).value ?? PositionData.zero;
    final total = data.duration.inMilliseconds;
    final progress = total == 0
        ? 0.0
        : (data.position.inMilliseconds / total).clamp(0.0, 1.0);
    final scheme = Theme.of(context).colorScheme;
    return CustomPaint(
      painter: _RingPainter(
        progress: progress,
        track: scheme.onSurface.withValues(alpha: 0.18),
        color: scheme.primary,
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  _RingPainter({
    required this.progress,
    required this.track,
    required this.color,
  });

  final double progress;
  final Color track;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    const stroke = 3.0;
    final rect = Offset.zero & size;
    final ring = rect.deflate(stroke / 2);
    canvas.drawArc(
      ring,
      0,
      math.pi * 2,
      false,
      Paint()
        ..color = track
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke,
    );
    canvas.drawArc(
      ring,
      -math.pi / 2,
      math.pi * 2 * progress,
      false,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = stroke,
    );
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.progress != progress || old.color != color || old.track != track;
}

/// Expands into the full-screen Now Playing view with a slide-up transition.
void openNowPlaying(BuildContext context) {
  Navigator.of(context, rootNavigator: true).push(
    PageRouteBuilder<void>(
      transitionDuration: const Duration(milliseconds: 420),
      reverseTransitionDuration: const Duration(milliseconds: 320),
      pageBuilder: (_, _, _) => const NowPlayingScreen(),
      transitionsBuilder: (context, animation, _, child) {
        final curved = CurvedAnimation(
          parent: animation,
          curve: Curves.easeOutCubic,
          reverseCurve: Curves.easeInCubic,
        );
        return SlideTransition(
          position: Tween(
            begin: const Offset(0, 1),
            end: Offset.zero,
          ).animate(curved),
          child: child,
        );
      },
    ),
  );
}
