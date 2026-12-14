import 'dart:io';

import 'package:flutter/material.dart';

import '../theme/glass_theme.dart';

/// Cover art from a cached file, with a frosted music-note placeholder.
class Artwork extends StatelessWidget {
  const Artwork({
    super.key,
    required this.path,
    required this.size,
    this.radius = 14,
    this.circle = false,
    this.icon = Icons.music_note_rounded,
  });

  final String? path;
  final double size;
  final double radius;
  final bool circle;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final cache = (size * dpr).round();
    final placeholder = ArtworkPlaceholder(size: size, icon: icon);
    final image = path == null
        ? placeholder
        : Image.file(
            File(path!),
            width: size,
            height: size,
            fit: BoxFit.cover,
            cacheWidth: cache,
            gaplessPlayback: true,
            filterQuality: FilterQuality.medium,
            errorBuilder: (_, _, _) => placeholder,
          );
    return SizedBox(
      width: size,
      height: size,
      child: circle
          ? ClipOval(child: image)
          : ClipRRect(
              borderRadius: BorderRadius.circular(radius),
              child: image,
            ),
    );
  }
}

class ArtworkPlaceholder extends StatelessWidget {
  const ArtworkPlaceholder({
    super.key,
    required this.size,
    this.icon = Icons.music_note_rounded,
  });

  final double size;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final glass = GlassTheme.of(context);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color.alphaBlend(
              scheme.primary.withValues(alpha: 0.35),
              glass.background,
            ),
            Color.alphaBlend(glass.fillStrong, glass.background),
          ],
        ),
      ),
      child: Icon(
        icon,
        size: size * 0.42,
        color: scheme.onSurface.withValues(alpha: 0.55),
      ),
    );
  }
}
