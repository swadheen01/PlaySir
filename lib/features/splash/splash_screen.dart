import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Base colour of the splash. Matches `@color/splash_background` (Android) and
/// the LaunchScreen.storyboard background (iOS), so the native launch window
/// hands over to Flutter without a visible change.
const splashBackground = Color(0xFF070C18);

const _accent = Color(0xFF2F7BFF);
const _violet = Color(0xFF7B5CFF);

/// The logo, split into its four parts. All four images share one canvas, so
/// stacking them unmodified rebuilds the full logo.
const _triangleAsset = 'assets/splash/logo_triangle.png';
const _hatAsset = 'assets/splash/logo_hat.png';
const _bowTieAsset = 'assets/splash/logo_bow_tie.png';
const _noteAsset = 'assets/splash/logo_note.png';

/// Pivot points of each part inside the logo canvas (from the artwork).
const _triangleCentre = Alignment(0.11, 0.2);
const _hatPivot = Alignment(-0.25, -0.54);
const _bowTiePivot = Alignment(0.0, 0.75);
const _notePivot = Alignment(-0.06, 0.07);

/// The triangle is "drawn" clockwise starting just before its top tip, which
/// sits under the hat brim.
const _triangleSweepStart = -95 * math.pi / 180;

/// Cold-start splash: the PlaySir logo assembles itself one part at a time.
/// First the play triangle traces itself in, then the top hat drops on, then
/// the bow tie pops in, and last the music note floats up. The name appears
/// once the logo is complete.
///
/// [onFinished] fires once the intro has played. The splash keeps a gentle
/// breathing glow after that, for as long as the app is still starting.
class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key, required this.onFinished, this.error});

  final VoidCallback onFinished;

  /// Shown under the logo if startup failed.
  final Object? error;

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with TickerProviderStateMixin {
  late final AnimationController _intro = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2500),
  );
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1600),
  );
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    _start();
  }

  Future<void> _start() async {
    // Decode the four layers first, so no part pops in late.
    await Future.wait([
      for (final asset in const [
        _triangleAsset,
        _hatAsset,
        _bowTieAsset,
        _noteAsset,
      ])
        precacheImage(AssetImage(asset), context),
    ]).timeout(const Duration(seconds: 1), onTimeout: () => const []);
    if (!mounted) return;

    final reduceMotion = WidgetsBinding
        .instance
        .platformDispatcher
        .accessibilityFeatures
        .disableAnimations;
    if (reduceMotion) {
      _intro.value = 1;
      await Future<void>.delayed(const Duration(milliseconds: 600));
    } else {
      await _intro.forward();
      // Let the finished logo sit for a moment before moving on.
      await Future<void>.delayed(const Duration(milliseconds: 250));
    }
    if (!mounted) return;
    _pulse.repeat(reverse: true);
    widget.onFinished();
  }

  @override
  void dispose() {
    _intro.dispose();
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light.copyWith(
        statusBarColor: Colors.transparent,
        systemNavigationBarColor: splashBackground,
      ),
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: ColoredBox(
          color: splashBackground,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final logoSize = math.min(
                constraints.biggest.shortestSide * 0.46,
                220.0,
              );
              return AnimatedBuilder(
                animation: Listenable.merge([_intro, _pulse]),
                builder: (context, _) => _buildFrame(logoSize),
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _buildFrame(double size) {
    final t = _intro.value;
    final breathe = Curves.easeInOut.transform(_pulse.value);

    return Stack(
      fit: StackFit.expand,
      children: [
        _Backdrop(progress: _interval(t, 0, 0.45, Curves.easeOut)),
        Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Semantics(
                label: 'PlaySir',
                image: true,
                child: SizedBox.square(
                  dimension: size,
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      Positioned.fill(
                        child: _Halo(
                          glow: _interval(t, 0.1, 0.9, Curves.easeOut),
                          ripple: _interval(t, 0.84, 1, Curves.easeOutCubic),
                          breathe: breathe,
                        ),
                      ),
                      Positioned.fill(child: _logo(t, size)),
                    ],
                  ),
                ),
              ),
              SizedBox(height: size * 0.16),
              _title(t),
              if (widget.error != null) _errorText(widget.error!),
            ],
          ),
        ),
      ],
    );
  }

  /// The four parts, each with its own entrance, tinted with a soft gradient.
  Widget _logo(double t, double size) {
    // 1. Triangle: traced clockwise like a pen stroke, 0% - 34%.
    final traceT = _interval(t, 0, 0.34, Curves.easeInOutCubic);
    final triangle = Opacity(
      opacity: _interval(t, 0, 0.08, Curves.easeOut),
      child: Transform.scale(
        scale: 0.94 + 0.06 * _interval(t, 0, 0.4, Curves.easeOutCubic),
        alignment: _triangleCentre,
        child: traceT >= 1
            ? const _Layer(_triangleAsset)
            : ShaderMask(
                blendMode: BlendMode.dstIn,
                shaderCallback: (bounds) => _traceShader(bounds, traceT),
                child: const _Layer(_triangleAsset),
              ),
      ),
    );

    // 2. Hat: drops in with a slight tilt and settles with a small bounce,
    //    30% - 60%.
    final hatT = _rawInterval(t, 0.30, 0.60);
    final hat = hatT <= 0
        ? null
        : Opacity(
            opacity: _interval(t, 0.30, 0.40, Curves.easeOut),
            child: Transform.translate(
              offset: Offset(
                0,
                -size * 0.42 * (1 - Curves.easeOutBack.transform(hatT)),
              ),
              child: Transform.rotate(
                angle: -0.45 * (1 - Curves.easeOutCubic.transform(hatT)),
                alignment: _hatPivot,
                child: const _Layer(_hatAsset),
              ),
            ),
          );

    // 3. Bow tie: springs open from its knot with a little wiggle, 54% - 82%.
    final tieT = _rawInterval(t, 0.54, 0.82);
    final bowTie = tieT <= 0
        ? null
        : Opacity(
            opacity: _interval(t, 0.54, 0.62, Curves.easeOut),
            child: Transform.rotate(
              angle: 0.5 * (1 - Curves.easeOutBack.transform(tieT)),
              alignment: _bowTiePivot,
              child: Transform.scale(
                scale: const ElasticOutCurve(0.55).transform(tieT),
                alignment: _bowTiePivot,
                child: const _Layer(_bowTieAsset),
              ),
            ),
          );

    // 4. Music note: floats up into place, 72% - 100%.
    final noteT = _rawInterval(t, 0.72, 1);
    final note = noteT <= 0
        ? null
        : Opacity(
            opacity: _interval(t, 0.72, 0.84, Curves.easeOut),
            child: Transform.translate(
              offset: Offset(
                0,
                size * 0.14 * (1 - Curves.easeOutCubic.transform(noteT)),
              ),
              child: Transform.rotate(
                angle: -0.3 * (1 - Curves.easeOutCubic.transform(noteT)),
                alignment: _notePivot,
                child: Transform.scale(
                  scale: 0.55 + 0.45 * Curves.easeOutBack.transform(noteT),
                  alignment: _notePivot,
                  child: const _Layer(_noteAsset),
                ),
              ),
            ),
          );

    return ShaderMask(
      blendMode: BlendMode.srcIn,
      shaderCallback: (bounds) => const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Colors.white, Color(0xFFD6E4FF)],
      ).createShader(bounds),
      child: Stack(
        fit: StackFit.expand,
        clipBehavior: Clip.none,
        children: [triangle, ?hat, ?bowTie, ?note],
      ),
    );
  }

  /// Reveals the triangle angle by angle around its centre, with a soft
  /// leading edge so it reads like a stroke being drawn.
  Shader _traceShader(Rect bounds, double progress) {
    // The last ~10% of the turn is the gap hidden under the hat brim.
    final reached = progress * 0.9;
    const softEdge = 0.05;
    return SweepGradient(
      center: _triangleCentre,
      colors: const [
        Colors.white,
        Colors.white,
        Colors.transparent,
        Colors.transparent,
      ],
      stops: [
        0,
        (reached - softEdge).clamp(0.0, 1.0),
        reached.clamp(0.0, 1.0),
        1,
      ],
      transform: const _RotateAround(_triangleSweepStart, _triangleCentre),
    ).createShader(bounds);
  }

  Widget _title(double t) {
    final titleT = _interval(t, 0.80, 1, Curves.easeOutCubic);
    final taglineT = _interval(t, 0.86, 1, Curves.easeOutCubic);
    return DefaultTextStyle(
      style: const TextStyle(
        color: Colors.white,
        decoration: TextDecoration.none,
        fontWeight: FontWeight.w400,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Opacity(
            opacity: titleT,
            child: Transform.translate(
              offset: Offset(0, 14 * (1 - titleT)),
              child: Text(
                'PlaySir',
                style: TextStyle(
                  fontSize: 32,
                  fontWeight: FontWeight.w700,
                  // Letters draw together as the title settles.
                  letterSpacing: 1.2 + 6 * (1 - titleT),
                ),
              ),
            ),
          ),
          const SizedBox(height: 6),
          Opacity(
            opacity: taglineT * 0.6,
            child: const Text(
              'Your music. Offline.',
              style: TextStyle(fontSize: 14, letterSpacing: 0.6),
            ),
          ),
        ],
      ),
    );
  }

  Widget _errorText(Object error) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(32, 28, 32, 0),
      child: DefaultTextStyle(
        style: const TextStyle(
          color: Color(0xFFFF8A8A),
          fontSize: 13,
          decoration: TextDecoration.none,
        ),
        textAlign: TextAlign.center,
        child: Text("PlaySir couldn't start.\n$error"),
      ),
    );
  }
}

/// One logo part, filling the logo canvas.
class _Layer extends StatelessWidget {
  const _Layer(this.asset);

  final String asset;

  @override
  Widget build(BuildContext context) => Image.asset(
    asset,
    fit: BoxFit.contain,
    filterQuality: FilterQuality.medium,
    gaplessPlayback: true,
  );
}

/// Dark background with the app's two coloured light blobs fading in.
class _Backdrop extends StatelessWidget {
  const _Backdrop({required this.progress});

  final double progress;

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: RadialGradient(
              center: const Alignment(-0.9, -0.85),
              radius: 1.1,
              colors: [
                _accent.withValues(alpha: 0.30 * progress),
                _accent.withValues(alpha: 0),
              ],
            ),
          ),
        ),
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: RadialGradient(
              center: const Alignment(1, 0.95),
              radius: 1.0,
              colors: [
                _violet.withValues(alpha: 0.22 * progress),
                _violet.withValues(alpha: 0),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// Soft glow behind the logo, a ripple ring when it completes, and a slow
/// breathing pulse while the app finishes starting.
class _Halo extends StatelessWidget {
  const _Halo({
    required this.glow,
    required this.ripple,
    required this.breathe,
  });

  final double glow;
  final double ripple;
  final double breathe;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      painter: _HaloPainter(glow: glow, ripple: ripple, breathe: breathe),
    );
  }
}

class _HaloPainter extends CustomPainter {
  _HaloPainter({
    required this.glow,
    required this.ripple,
    required this.breathe,
  });

  final double glow;
  final double ripple;
  final double breathe;

  @override
  void paint(Canvas canvas, Size size) {
    final centre = size.center(Offset.zero);
    final base = size.shortestSide;

    if (glow > 0) {
      final radius = base * (0.75 + 0.06 * breathe);
      canvas.drawCircle(
        centre,
        radius,
        Paint()
          ..shader = RadialGradient(
            colors: [
              _accent.withValues(alpha: (0.38 + 0.10 * breathe) * glow),
              _accent.withValues(alpha: 0),
            ],
          ).createShader(Rect.fromCircle(center: centre, radius: radius)),
      );
    }

    // One ring that expands and fades, like a sound wave, as the logo completes.
    if (ripple > 0 && ripple < 1) {
      canvas.drawCircle(
        centre,
        base * (0.42 + 0.55 * ripple),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.5 * (1 - ripple) + 0.5
          ..color = Colors.white.withValues(alpha: 0.35 * (1 - ripple)),
      );
    }
  }

  @override
  bool shouldRepaint(_HaloPainter old) =>
      old.glow != glow || old.ripple != ripple || old.breathe != breathe;
}

/// Rotates a gradient around [centre] (inside the painted bounds) instead of
/// the bounds' middle, so the sweep starts exactly where the stroke begins.
class _RotateAround extends GradientTransform {
  const _RotateAround(this.radians, this.centre);

  final double radians;
  final Alignment centre;

  @override
  Matrix4 transform(Rect bounds, {TextDirection? textDirection}) {
    final c = centre.withinRect(bounds);
    return Matrix4.translationValues(c.dx, c.dy, 0)
      ..multiply(Matrix4.rotationZ(radians))
      ..multiply(Matrix4.translationValues(-c.dx, -c.dy, 0));
  }
}

/// Progress of [t] through [begin]..[end], clamped to 0..1.
double _rawInterval(double t, double begin, double end) =>
    ((t - begin) / (end - begin)).clamp(0.0, 1.0);

double _interval(double t, double begin, double end, Curve curve) =>
    curve.transform(_rawInterval(t, begin, end));
