import 'dart:ui';

import 'package:flutter/material.dart';

import '../theme/glass_theme.dart';

/// Base colour + soft coloured glows. Every page sits on one of these so the
/// translucent panels above have something to frost.
class GlassBackground extends StatelessWidget {
  const GlassBackground({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final glass = GlassTheme.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(color: glass.background),
      child: CustomPaint(painter: _GlowPainter(glass.glows), child: child),
    );
  }
}

class _GlowPainter extends CustomPainter {
  _GlowPainter(this.glows);

  final List<Color> glows;

  static const List<(Offset, double)> _spots = [
    (Offset(0.05, 0.08), 0.85),
    (Offset(1.0, 0.48), 0.75),
    (Offset(0.15, 1.0), 0.9),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    for (var i = 0; i < glows.length && i < _spots.length; i++) {
      final (pos, radiusFactor) = _spots[i];
      final center = Offset(pos.dx * size.width, pos.dy * size.height);
      final radius = size.width * radiusFactor;
      final paint = Paint()
        ..shader = RadialGradient(
          colors: [glows[i], glows[i].withValues(alpha: 0)],
        ).createShader(Rect.fromCircle(center: center, radius: radius));
      canvas.drawCircle(center, radius, paint);
    }
  }

  @override
  bool shouldRepaint(_GlowPainter old) => old.glows != glows;
}

/// A page: glass background + transparent [Scaffold].
class GlassPage extends StatelessWidget {
  const GlassPage({super.key, required this.body, this.appBar});

  final Widget body;
  final PreferredSizeWidget? appBar;

  @override
  Widget build(BuildContext context) {
    return GlassBackground(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: appBar,
        body: body,
      ),
    );
  }
}

/// Frosted panel: translucent gradient fill, hairline border, optional
/// backdrop blur. Use `blur: false` inside scrolling lists (cheaper; the
/// background there is static so it looks the same).
class GlassPanel extends StatelessWidget {
  const GlassPanel({
    super.key,
    required this.child,
    this.radius = 24,
    this.padding = EdgeInsets.zero,
    this.margin,
    this.blur = true,
    this.strong = false,
    this.onTap,
    this.onLongPress,
    this.width,
    this.height,
    this.tint,
  });

  final Widget child;
  final double radius;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry? margin;
  final bool blur;
  final bool strong;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final double? width;
  final double? height;

  /// Optional colour wash mixed into the fill (e.g. the accent colour).
  final Color? tint;

  @override
  Widget build(BuildContext context) {
    final glass = GlassTheme.of(context);
    final borderRadius = BorderRadius.circular(radius);
    var fill = strong ? glass.fillStrong : glass.fill;
    if (tint != null) fill = Color.alphaBlend(tint!, fill);

    Widget content = Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        borderRadius: borderRadius,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            fill,
            fill.withValues(alpha: fill.a * 0.45),
          ],
        ),
        border: Border.all(color: glass.border),
      ),
      foregroundDecoration: BoxDecoration(
        borderRadius: borderRadius,
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.center,
          colors: [
            glass.highlight.withValues(alpha: glass.highlight.a * 0.25),
            Colors.transparent,
          ],
        ),
      ),
      padding: padding,
      child: child,
    );

    if (onTap != null || onLongPress != null) {
      content = Material(
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: borderRadius,
          onTap: onTap,
          onLongPress: onLongPress,
          child: content,
        ),
      );
    }
    if (blur) {
      content = BackdropFilter(
        filter: ImageFilter.blur(
          sigmaX: glass.blurSigma,
          sigmaY: glass.blurSigma,
        ),
        child: content,
      );
    }
    content = ClipRRect(borderRadius: borderRadius, child: content);
    if (margin != null) content = Padding(padding: margin!, child: content);
    return content;
  }
}

/// Round frosted icon button.
class GlassIconButton extends StatelessWidget {
  const GlassIconButton({
    super.key,
    required this.icon,
    required this.onPressed,
    this.size = 44,
    this.iconSize = 22,
    this.tooltip,
    this.active = false,
    this.blur = false,
  });

  final IconData icon;
  final VoidCallback? onPressed;
  final double size;
  final double iconSize;
  final String? tooltip;
  final bool active;
  final bool blur;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final button = GlassPanel(
      radius: size / 2,
      blur: blur,
      strong: active,
      width: size,
      height: size,
      onTap: onPressed,
      child: Center(
        child: Icon(
          icon,
          size: iconSize,
          color: active ? scheme.primary : scheme.onSurface,
        ),
      ),
    );
    return tooltip == null ? button : Tooltip(message: tooltip!, child: button);
  }
}

/// Pill button with icon + label. [primary] fills it with the accent colour.
class GlassButton extends StatelessWidget {
  const GlassButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.primary = false,
    this.expand = false,
    this.height = 48,
  });

  final String label;
  final IconData? icon;
  final VoidCallback? onPressed;
  final bool primary;
  final bool expand;
  final double height;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final fg = primary ? scheme.onPrimary : scheme.onSurface;
    final row = Row(
      mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (icon != null) ...[
          Icon(icon, size: 20, color: fg),
          const SizedBox(width: 8),
        ],
        Flexible(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.labelLarge?.copyWith(
              color: fg,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ],
    );
    final content = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: row,
    );
    final opacity = onPressed == null ? 0.45 : 1.0;
    if (primary) {
      return Opacity(
        opacity: opacity,
        child: Material(
          color: scheme.primary,
          shape: const StadiumBorder(),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onPressed,
            child: SizedBox(height: height, child: content),
          ),
        ),
      );
    }
    return Opacity(
      opacity: opacity,
      child: GlassPanel(
        radius: height / 2,
        blur: false,
        height: height,
        onTap: onPressed,
        child: content,
      ),
    );
  }
}

/// Section title used in scrolling pages.
class SectionHeader extends StatelessWidget {
  const SectionHeader(this.title, {super.key, this.trailing, this.padding});

  final String title;
  final Widget? trailing;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: padding ?? const EdgeInsets.fromLTRB(20, 20, 12, 8),
      child: Row(
        children: [
          Expanded(
            child: Text(title, style: Theme.of(context).textTheme.titleMedium),
          ),
          ?trailing,
        ],
      ),
    );
  }
}

/// Shows a frosted modal bottom sheet.
Future<T?> showGlassSheet<T>(
  BuildContext context, {
  required WidgetBuilder builder,
  bool expand = false,
  bool useRootNavigator = true,
}) {
  return showModalBottomSheet<T>(
    context: context,
    useRootNavigator: useRootNavigator,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    barrierColor: Colors.black.withValues(alpha: 0.35),
    builder: (context) => GlassSheet(expand: expand, child: builder(context)),
  );
}

/// Frame of a glass bottom sheet: blur, rounded top, drag handle.
class GlassSheet extends StatelessWidget {
  const GlassSheet({super.key, required this.child, this.expand = false});

  final Widget child;
  final bool expand;

  @override
  Widget build(BuildContext context) {
    final glass = GlassTheme.of(context);
    final scheme = Theme.of(context).colorScheme;
    const radius = BorderRadius.vertical(top: Radius.circular(32));
    return ClipRRect(
      borderRadius: radius,
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 30, sigmaY: 30),
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: radius,
            color: Color.alphaBlend(
              glass.fill,
              glass.background.withValues(alpha: 0.78),
            ),
            border: Border(top: BorderSide(color: glass.border)),
          ),
          child: SafeArea(
            top: false,
            child: Column(
              mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
              children: [
                const SizedBox(height: 10),
                Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: scheme.onSurface.withValues(alpha: 0.3),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                const SizedBox(height: 8),
                if (expand) Expanded(child: child) else Flexible(child: child),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Centered message card for empty / permission / error states.
class GlassMessage extends StatelessWidget {
  const GlassMessage({
    super.key,
    required this.icon,
    required this.title,
    this.message,
    this.action,
  });

  final IconData icon;
  final String title;
  final String? message;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: GlassPanel(
          blur: false,
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 48, color: theme.colorScheme.primary),
              const SizedBox(height: 16),
              Text(
                title,
                textAlign: TextAlign.center,
                style: theme.textTheme.titleLarge,
              ),
              if (message != null) ...[
                const SizedBox(height: 8),
                Text(
                  message!,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurface.withValues(alpha: 0.7),
                  ),
                ),
              ],
              if (action != null) ...[const SizedBox(height: 20), action!],
            ],
          ),
        ),
      ),
    );
  }
}
