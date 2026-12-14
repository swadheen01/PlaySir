import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../../core/audio/audio_providers.dart';
import '../../../core/platform/native_bridge.dart';

/// Whether the visualizer may read real audio levels.
///
/// Android's Visualizer effect needs the microphone permission even though it
/// only reads PlaySir's own output. Without it the bars use simulated motion.
final visualizerPermissionProvider = FutureProvider<bool>((ref) async {
  if (!Platform.isAndroid) return false;
  return Permission.microphone.isGranted;
});

/// Asks for the permission the real visualizer needs; refreshes the provider.
Future<bool> requestVisualizerPermission(WidgetRef ref) async {
  if (!Platform.isAndroid) return false;
  final status = await Permission.microphone.request();
  ref.invalidate(visualizerPermissionProvider);
  return status.isGranted;
}

/// Mirrored frequency bars that move with the music.
class AudioVisualizer extends ConsumerStatefulWidget {
  const AudioVisualizer({super.key, this.height = 44, this.barCount = 40});

  final double height;
  final int barCount;

  @override
  ConsumerState<AudioVisualizer> createState() => _AudioVisualizerState();
}

class _AudioVisualizerState extends ConsumerState<AudioVisualizer>
    with SingleTickerProviderStateMixin {
  late final Ticker _ticker = createTicker(_tick);
  late List<double> _levels = List.filled(widget.barCount, 0);
  List<double> _target = const [];
  StreamSubscription<List<double>>? _subscription;
  int? _attachedSession;
  bool _real = false;
  Duration _elapsed = Duration.zero;
  final Random _random = Random();
  late final List<double> _phases = List.generate(
    widget.barCount,
    (_) => _random.nextDouble() * 2 * pi,
  );

  @override
  void initState() {
    super.initState();
    _ticker.start();
  }

  @override
  void dispose() {
    _ticker.dispose();
    _detach();
    super.dispose();
  }

  Future<void> _attach(int sessionId) async {
    if (_attachedSession == sessionId) return;
    _detach();
    _attachedSession = sessionId;
    final bridge = NativeBridge.instance;
    _subscription = bridge.visualizerStream.listen((bars) => _target = bars);
    final ok = await bridge.startVisualizer(sessionId);
    if (!mounted) return;
    setState(() => _real = ok);
    if (!ok) _detach(keepSession: true);
  }

  void _detach({bool keepSession = false}) {
    _subscription?.cancel();
    _subscription = null;
    if (!keepSession) _attachedSession = null;
    if (Platform.isAndroid) unawaited(NativeBridge.instance.stopVisualizer());
    _real = false;
    _target = const [];
  }

  void _tick(Duration elapsed) {
    final dt = (elapsed - _elapsed).inMicroseconds / 1e6;
    _elapsed = elapsed;
    final playing = ref.read(isPlayingProvider);
    // Paused and settled: nothing to animate.
    if (!playing && _levels.every((l) => l < 0.002)) return;
    final count = widget.barCount;
    final next = List<double>.filled(count, 0);
    final t = elapsed.inMicroseconds / 1e6;

    for (var i = 0; i < count; i++) {
      double target;
      if (!playing) {
        target = 0;
      } else if (_real && _target.isNotEmpty) {
        // Map bar i onto the native bars (lower bars = bass).
        final source =
            _target[(i * _target.length / count).floor().clamp(
              0,
              _target.length - 1,
            )];
        target = source;
      } else {
        // Simulated: layered waves, livelier in the bass.
        final bass = 1 - i / count;
        final wave =
            0.5 +
            0.25 * sin(t * (2.2 + bass * 3) + _phases[i]) +
            0.15 * sin(t * 5.3 + _phases[i] * 2) +
            0.10 * sin(t * 9.1 + i * 0.7);
        target = (wave * (0.45 + 0.55 * bass)).clamp(0.05, 1.0);
      }
      // Fast attack, slower release, so peaks feel punchy but not jittery.
      final current = _levels[i];
      final rate = target > current ? 18.0 : 5.0;
      next[i] = current + (target - current) * min(1.0, rate * dt);
    }
    setState(() => _levels = next);
  }

  @override
  Widget build(BuildContext context) {
    final permitted = ref.watch(visualizerPermissionProvider).value ?? false;
    final session = ref.watch(audioSessionIdProvider).value;
    final playing = ref.watch(isPlayingProvider);
    if (permitted && session != null && playing) {
      unawaited(_attach(session));
    } else if (_attachedSession != null && (!permitted || !playing)) {
      _detach();
    }

    final scheme = Theme.of(context).colorScheme;
    return RepaintBoundary(
      child: SizedBox(
        height: widget.height,
        width: double.infinity,
        child: CustomPaint(
          painter: _BarsPainter(
            levels: _levels,
            from: scheme.primary,
            to: scheme.tertiary,
          ),
        ),
      ),
    );
  }
}

class _BarsPainter extends CustomPainter {
  _BarsPainter({required this.levels, required this.from, required this.to});

  final List<double> levels;
  final Color from;
  final Color to;

  @override
  void paint(Canvas canvas, Size size) {
    if (levels.isEmpty) return;
    final gap = size.width / levels.length;
    final barWidth = gap * 0.55;
    final mid = size.height / 2;
    final paint = Paint()
      ..shader = LinearGradient(
        colors: [from, to],
      ).createShader(Offset.zero & size);
    for (var i = 0; i < levels.length; i++) {
      final h = max(barWidth, levels[i] * size.height);
      final x = i * gap + (gap - barWidth) / 2;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(x, mid - h / 2, barWidth, h),
          Radius.circular(barWidth / 2),
        ),
        paint..color = Colors.white.withValues(alpha: 0.35 + 0.65 * levels[i]),
      );
    }
  }

  @override
  bool shouldRepaint(_BarsPainter old) => true;
}
