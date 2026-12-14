import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/audio/audio_providers.dart';
import '../../core/theme/theme_providers.dart';
import '../../core/widgets/artwork.dart';
import '../../core/widgets/glass.dart';
import 'now_playing_screen.dart';
import 'widgets/player_controls.dart';

const String nowPlayingArtHeroTag = 'now-playing-art';

/// Frosted mini-player floating above the navigation bar.
/// Tap or swipe up to expand; swipe sideways to change track.
class MiniPlayer extends ConsumerWidget {
  const MiniPlayer({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final item = ref.watch(currentMediaItemProvider).value;
    final artPath = ref.watch(currentArtPathProvider);
    final handler = ref.read(audioHandlerProvider);
    final theme = Theme.of(context);

    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 300),
      transitionBuilder: (child, animation) => SizeTransition(
        sizeFactor: animation,
        alignment: Alignment.bottomCenter,
        child: FadeTransition(opacity: animation, child: child),
      ),
      child: item == null
          ? const SizedBox(width: double.infinity)
          : Padding(
              key: const ValueKey('mini'),
              padding: const EdgeInsets.only(bottom: 8),
              child: GestureDetector(
                onVerticalDragEnd: (d) {
                  if ((d.primaryVelocity ?? 0) < -200) openNowPlaying(context);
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
                  padding: const EdgeInsets.fromLTRB(10, 8, 6, 8),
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
                      const PlayPauseButton(
                        width: 52,
                        height: 44,
                        iconSize: 26,
                      ),
                      IconButton(
                        tooltip: 'Next',
                        onPressed: handler.skipToNext,
                        icon: const Icon(Icons.skip_next_rounded),
                      ),
                    ],
                  ),
                ),
              ),
            ),
    );
  }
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
