import 'dart:math';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/audio/audio_providers.dart';
import '../../../core/audio/playsir_audio_handler.dart';
import '../../../core/theme/glass_theme.dart';
import '../../../core/utils/duration_format.dart';
import 'album_art.dart';

/// The spinning disc wrapped in a round seek ring.
///
/// The ring shows the track progress clockwise from 12 o'clock. Touch the
/// ring anywhere and drag around it to scrub; the new position is applied on
/// release. Touches on the disc itself are left alone, so the Now Playing
/// screen can still be dragged down to close.
class CircularSeekArt extends ConsumerStatefulWidget {
  const CircularSeekArt({super.key, required this.artPath, required this.size});

  final String? artPath;
  final double size;

  @override
  ConsumerState<CircularSeekArt> createState() => _CircularSeekArtState();
}

class _CircularSeekArtState extends ConsumerState<CircularSeekArt> {
  /// Fraction 0..1 while the user drags, null otherwise.
  double? _dragFraction;

  /// Disc diameter relative to the whole widget; the ring sits outside it.
  static const _discFactor = 0.80;

  /// Ring stroke centre, relative to the widget radius.
  static const _ringFactor = 0.92;

  Offset get _centre => Offset(widget.size / 2, widget.size / 2);

  /// True when [local] is on the ring band (outside the disc's middle).
  bool _onRing(Offset local) {
    final distance = (local - _centre).distance;
    final radius = widget.size / 2;
    return distance >= radius * _discFactor * 0.92 && distance <= radius * 1.08;
  }

  double _fractionAt(Offset local) {
    final v = local - _centre;
    // 0 at 12 o'clock, growing clockwise.
    var angle = atan2(v.dy, v.dx) + pi / 2;
    if (angle < 0) angle += 2 * pi;
    return angle / (2 * pi);
  }

  void _update(Offset local) {
    var next = _fractionAt(local);
    final previous = _dragFraction;
    // Don't wrap across 12 o'clock: stick to the start or the end instead.
    if (previous != null) {
      if (previous > 0.75 && next < 0.25) next = 1;
      if (previous < 0.25 && next > 0.75) next = 0;
    }
    if (next != _dragFraction) setState(() => _dragFraction = next);
  }

  void _commit(Duration duration) {
    final fraction = _dragFraction;
    setState(() => _dragFraction = null);
    if (fraction == null || duration == Duration.zero) return;
    // Seeking to the very end would skip the track; stop just short of it.
    final ms = (duration.inMilliseconds * fraction)
        .clamp(0, max(0, duration.inMilliseconds - 500))
        .round();
    ref.read(audioHandlerProvider).seek(Duration(milliseconds: ms));
  }

  @override
  Widget build(BuildContext context) {
    final data = ref.watch(positionDataProvider).value ?? PositionData.zero;
    final scheme = Theme.of(context).colorScheme;
    final glass = GlassTheme.of(context);
    final size = widget.size;
    final durationMs = data.duration.inMilliseconds;
    final canSeek = durationMs > 0;
    final playedFraction = canSeek
        ? (data.position.inMilliseconds / durationMs).clamp(0.0, 1.0)
        : 0.0;
    final bufferedFraction = canSeek
        ? (data.bufferedPosition.inMilliseconds / durationMs).clamp(0.0, 1.0)
        : 0.0;
    final dragging = _dragFraction != null;
    final shownFraction = _dragFraction ?? playedFraction;
    final ab = ref.watch(abRepeatProvider).value ?? ABRepeat.off;
    double? fractionOf(Duration? d) => d == null || !canSeek
        ? null
        : (d.inMilliseconds / durationMs).clamp(0.0, 1.0);

    return Semantics(
      slider: true,
      label: 'Seek',
      value: Duration(
        milliseconds: (durationMs * shownFraction).round(),
      ).toTimestamp(),
      child: RawGestureDetector(
        behavior: HitTestBehavior.translucent,
        gestures: {
          _RingPanRecognizer:
              GestureRecognizerFactoryWithHandlers<_RingPanRecognizer>(
                () => _RingPanRecognizer(isOnRing: _onRing),
                (recognizer) {
                  recognizer
                    ..isOnRing = _onRing
                    ..onStart = canSeek
                        ? (d) {
                            HapticFeedback.selectionClick();
                            _update(d.localPosition);
                          }
                        : null
                    ..onUpdate = canSeek
                        ? (d) => _update(d.localPosition)
                        : null
                    ..onEnd = canSeek ? (_) => _commit(data.duration) : null
                    ..onCancel = () => setState(() => _dragFraction = null);
                },
              ),
        },
        child: SizedBox.square(
          dimension: size,
          child: Stack(
            alignment: Alignment.center,
            children: [
              Positioned.fill(
                child: CustomPaint(
                  painter: _RingPainter(
                    played: shownFraction,
                    buffered: bufferedFraction,
                    ringFactor: _ringFactor,
                    track: scheme.onSurface.withValues(alpha: 0.12),
                    tick: scheme.onSurface.withValues(alpha: 0.16),
                    start: scheme.primary,
                    end: scheme.tertiary,
                    bufferedColor: scheme.onSurface.withValues(alpha: 0.22),
                    thumb: Colors.white,
                    thumbGlow: scheme.primary,
                    dragging: dragging,
                    loopStart: fractionOf(ab.a),
                    loopEnd: fractionOf(ab.b),
                    loopColor: scheme.tertiary,
                  ),
                ),
              ),
              SpinningDiscArt(
                artPath: widget.artPath,
                size: size * _discFactor,
              ),
              // Time bubble while scrubbing.
              IgnorePointer(
                child: AnimatedOpacity(
                  opacity: dragging ? 1 : 0,
                  duration: const Duration(milliseconds: 160),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 8,
                    ),
                    decoration: ShapeDecoration(
                      shape: StadiumBorder(
                        side: BorderSide(color: glass.highlight),
                      ),
                      color: glass.background.withValues(alpha: 0.85),
                    ),
                    child: Text(
                      '${Duration(milliseconds: (durationMs * shownFraction).round()).toTimestamp()}'
                      ' / ${data.duration.toTimestamp()}',
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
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

/// A pan recogniser that only takes pointers landing on the ring, and wins
/// the gesture arena at once, so scrubbing never turns into the screen's
/// drag-down-to-close.
class _RingPanRecognizer extends PanGestureRecognizer {
  _RingPanRecognizer({required this.isOnRing});

  bool Function(Offset local) isOnRing;

  @override
  bool isPointerAllowed(PointerEvent event) =>
      super.isPointerAllowed(event) && isOnRing(event.localPosition);

  @override
  void addAllowedPointer(PointerDownEvent event) {
    super.addAllowedPointer(event);
    resolve(GestureDisposition.accepted);
  }

  @override
  String get debugDescription => 'ring pan';
}

class _RingPainter extends CustomPainter {
  _RingPainter({
    required this.played,
    required this.buffered,
    required this.ringFactor,
    required this.track,
    required this.tick,
    required this.start,
    required this.end,
    required this.bufferedColor,
    required this.thumb,
    required this.thumbGlow,
    required this.dragging,
    required this.loopColor,
    this.loopStart,
    this.loopEnd,
  });

  final double played;
  final double buffered;
  final double ringFactor;
  final Color track;
  final Color tick;
  final Color start;
  final Color end;
  final Color bufferedColor;
  final Color thumb;
  final Color thumbGlow;
  final bool dragging;

  /// A-B repeat points as fractions of the track (null when not set).
  final double? loopStart;
  final double? loopEnd;
  final Color loopColor;

  @override
  void paint(Canvas canvas, Size size) {
    final centre = size.center(Offset.zero);
    final radius = size.shortestSide / 2 * ringFactor;
    final stroke = size.shortestSide * 0.022 + (dragging ? 2 : 0);
    final rect = Rect.fromCircle(center: centre, radius: radius);
    const top = -pi / 2;

    // Fine ticks just outside the ring, like a dial.
    final tickPaint = Paint()
      ..color = tick
      ..strokeWidth = 1.2
      ..strokeCap = StrokeCap.round;
    const tickCount = 60;
    for (var i = 0; i < tickCount; i++) {
      final a = top + i * 2 * pi / tickCount;
      final major = i % 5 == 0;
      final inner = radius + stroke * 1.2;
      final outer = inner + (major ? stroke * 1.3 : stroke * 0.7);
      final dir = Offset(cos(a), sin(a));
      canvas.drawLine(centre + dir * inner, centre + dir * outer, tickPaint);
    }

    // Track and buffered part.
    canvas.drawCircle(
      centre,
      radius,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..color = track,
    );
    if (buffered > 0) {
      canvas.drawArc(
        rect,
        top,
        2 * pi * buffered,
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = stroke
          ..strokeCap = StrokeCap.round
          ..color = bufferedColor,
      );
    }

    // Played part with a colour sweep.
    if (played > 0) {
      canvas.drawArc(
        rect,
        top,
        2 * pi * played,
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = stroke
          ..strokeCap = StrokeCap.round
          ..shader = SweepGradient(
            colors: [start, end, start],
            transform: const GradientRotation(top),
          ).createShader(rect),
      );
    }

    // A-B repeat: the looping section as an outer band, with A and B dots.
    final loopA = loopStart;
    if (loopA != null) {
      final bandRadius = radius - stroke * 2.2;
      final loopB = loopEnd;
      if (loopB != null && loopB > loopA) {
        canvas.drawArc(
          Rect.fromCircle(center: centre, radius: bandRadius),
          top + 2 * pi * loopA,
          2 * pi * (loopB - loopA),
          false,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = stroke * 0.8
            ..strokeCap = StrokeCap.round
            ..color = loopColor.withValues(alpha: 0.75),
        );
      }
      for (final f in [loopA, ?loopB]) {
        final angle = top + 2 * pi * f;
        canvas.drawCircle(
          centre + Offset(cos(angle), sin(angle)) * bandRadius,
          stroke * 0.75,
          Paint()..color = loopColor,
        );
      }
    }

    // Thumb.
    final a = top + 2 * pi * played;
    final thumbCentre = centre + Offset(cos(a), sin(a)) * radius;
    final thumbRadius = stroke * (dragging ? 1.6 : 1.15);
    canvas.drawCircle(
      thumbCentre,
      thumbRadius * 2.2,
      Paint()
        ..color = thumbGlow.withValues(alpha: dragging ? 0.45 : 0.3)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8),
    );
    canvas.drawCircle(thumbCentre, thumbRadius, Paint()..color = thumb);
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.played != played ||
      old.buffered != buffered ||
      old.dragging != dragging ||
      old.loopStart != loopStart ||
      old.loopEnd != loopEnd ||
      old.start != start ||
      old.end != end ||
      old.track != track;
}
