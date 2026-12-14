import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/audio/audio_providers.dart';
import '../../../core/theme/glass_theme.dart';
import '../../../core/widgets/artwork.dart';

/// Vinyl-style disc: frosted outer ring, circular cover, centre spindle.
/// Rotates slowly while playing and freezes in place when paused.
class SpinningDiscArt extends ConsumerStatefulWidget {
  const SpinningDiscArt({super.key, required this.artPath, required this.size});

  final String? artPath;
  final double size;

  @override
  ConsumerState<SpinningDiscArt> createState() => _SpinningDiscArtState();
}

class _SpinningDiscArtState extends ConsumerState<SpinningDiscArt>
    with SingleTickerProviderStateMixin {
  late final AnimationController _rotation = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 24),
  );

  @override
  void dispose() {
    _rotation.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final playing = ref.watch(isPlayingProvider);
    if (playing && !_rotation.isAnimating) {
      _rotation.repeat();
    } else if (!playing && _rotation.isAnimating) {
      _rotation.stop();
    }
    final glass = GlassTheme.of(context);
    final scheme = Theme.of(context).colorScheme;
    final size = widget.size;
    final inner = size * 0.84;

    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: RadialGradient(
          colors: [
            glass.fillStrong,
            glass.fill.withValues(alpha: glass.fill.a * 0.4),
          ],
        ),
        border: Border.all(color: glass.border, width: 1.2),
        boxShadow: [
          BoxShadow(
            color: scheme.primary.withValues(alpha: 0.35),
            blurRadius: 60,
            spreadRadius: 4,
          ),
        ],
      ),
      alignment: Alignment.center,
      child: RotationTransition(
        turns: _rotation,
        child: Stack(
          alignment: Alignment.center,
          children: [
            Artwork(path: widget.artPath, size: inner, circle: true),
            // Groove rings for the vinyl feel.
            for (final f in const [0.98, 0.86, 0.72])
              Container(
                width: inner * f,
                height: inner * f,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.07),
                  ),
                ),
              ),
            Container(
              width: inner * 0.2,
              height: inner * 0.2,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: glass.background.withValues(alpha: 0.85),
                border: Border.all(color: glass.highlight, width: 1.5),
              ),
              alignment: Alignment.center,
              child: Container(
                width: inner * 0.05,
                height: inner * 0.05,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: scheme.onSurface.withValues(alpha: 0.6),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Rounded-square cover in a frosted frame.
class FramedSquareArt extends StatelessWidget {
  const FramedSquareArt({super.key, required this.artPath, required this.size});

  final String? artPath;
  final double size;

  @override
  Widget build(BuildContext context) {
    final glass = GlassTheme.of(context);
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: size,
      height: size,
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(36),
        color: glass.fill,
        border: Border.all(color: glass.border, width: 1.2),
        boxShadow: [
          BoxShadow(
            color: scheme.primary.withValues(alpha: 0.32),
            blurRadius: 60,
            offset: const Offset(0, 18),
          ),
        ],
      ),
      child: Artwork(path: artPath, size: size - 20, radius: 28),
    );
  }
}
