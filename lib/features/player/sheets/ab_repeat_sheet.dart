import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/audio/audio_providers.dart';
import '../../../core/audio/playsir_audio_handler.dart';
import '../../../core/utils/duration_format.dart';
import '../../../core/widgets/glass.dart';

/// Shortest section that can loop.
const Duration _minLoop = Duration(seconds: 1);

Future<void> showABRepeatSheet(BuildContext context) =>
    showGlassSheet<void>(context, builder: (_) => const ABRepeatSheet());

/// Step by step A-B repeat: 1. Select point A, 2. Select point B, 3. OK.
class ABRepeatSheet extends ConsumerStatefulWidget {
  const ABRepeatSheet({super.key});

  @override
  ConsumerState<ABRepeatSheet> createState() => _ABRepeatSheetState();
}

class _ABRepeatSheetState extends ConsumerState<ABRepeatSheet> {
  Duration? _a;
  Duration? _b;
  double? _dragValue;
  String? _hint;

  @override
  void initState() {
    super.initState();
    // Start from the loop that is running, if any.
    final current = ref.read(abRepeatProvider).value ?? ABRepeat.off;
    _a = current.a;
    _b = current.b;
  }

  PlaySirAudioHandler get _handler => ref.read(audioHandlerProvider);

  Duration get _position =>
      ref.read(positionDataProvider).value?.position ?? Duration.zero;

  void _selectA() {
    HapticFeedback.selectionClick();
    final a = _position;
    setState(() {
      _a = a;
      // A moved past B: B has to be chosen again.
      if (_b != null && _b! < a + _minLoop) _b = null;
      _hint = null;
    });
  }

  void _selectB() {
    final a = _a;
    if (a == null) return;
    final b = _position;
    if (b < a + _minLoop) {
      HapticFeedback.heavyImpact();
      setState(
        () => _hint =
            'Point B must be after point A. Play on a little, then try again.',
      );
      return;
    }
    HapticFeedback.selectionClick();
    setState(() {
      _b = b;
      _hint = null;
    });
  }

  Future<void> _confirm() async {
    final a = _a, b = _b;
    if (a == null || b == null) return;
    await _handler.setABRepeat(a, b);
    if (mounted) Navigator.of(context).pop();
  }

  void _stop() {
    _handler.clearABRepeat();
    Navigator.of(context).pop();
  }

  void _nudge(Duration by) {
    final data = ref.read(positionDataProvider).value;
    if (data == null) return;
    final target = data.position + by;
    _handler.seek(
      target < Duration.zero
          ? Duration.zero
          : target > data.duration
          ? data.duration
          : target,
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final data = ref.watch(positionDataProvider).value ?? PositionData.zero;
    final playing = ref.watch(isPlayingProvider);
    final looping =
        (ref.watch(abRepeatProvider).value ?? ABRepeat.off).isLooping;
    final maxMs = max(data.duration.inMilliseconds.toDouble(), 1.0);
    final value = (_dragValue ?? data.position.inMilliseconds.toDouble()).clamp(
      0.0,
      maxMs,
    );
    final a = _a, b = _b;
    final step = a == null ? 0 : (b == null ? 1 : 2);

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('A–B repeat', style: theme.textTheme.titleLarge),
          const SizedBox(height: 4),
          Text(
            'Loop one part of the song. Play or drag to where it should start, '
            'select point A, then do the same for point B.',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: scheme.onSurface.withValues(alpha: 0.7),
            ),
          ),
          const SizedBox(height: 12),

          // Position with A / B marks.
          SizedBox(
            height: 36,
            child: LayoutBuilder(
              builder: (context, constraints) {
                // Slider track is inset by the thumb radius on both sides.
                const inset = 24.0;
                final width = constraints.maxWidth - inset * 2;
                double x(Duration d) =>
                    inset + width * (d.inMilliseconds / maxMs).clamp(0.0, 1.0);
                return Stack(
                  clipBehavior: Clip.none,
                  children: [
                    if (a != null && b != null)
                      Positioned(
                        left: x(a),
                        width: max(2, x(b) - x(a)),
                        top: 14,
                        height: 8,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: scheme.tertiary.withValues(alpha: 0.35),
                            borderRadius: BorderRadius.circular(4),
                          ),
                        ),
                      ),
                    Positioned.fill(
                      child: Slider(
                        value: value,
                        max: maxMs,
                        onChanged: data.duration == Duration.zero
                            ? null
                            : (v) => setState(() => _dragValue = v),
                        onChangeEnd: (v) {
                          _handler.seek(Duration(milliseconds: v.round()));
                          setState(() => _dragValue = null);
                        },
                      ),
                    ),
                    if (a != null)
                      _PointMark(
                        left: x(a),
                        label: 'A',
                        color: scheme.tertiary,
                      ),
                    if (b != null)
                      _PointMark(
                        left: x(b),
                        label: 'B',
                        color: scheme.tertiary,
                      ),
                  ],
                );
              },
            ),
          ),
          Row(
            children: [
              Text(
                Duration(milliseconds: value.round()).toTimestamp(),
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w800,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              const Spacer(),
              IconButton(
                tooltip: 'Back 5 seconds',
                onPressed: () => _nudge(const Duration(seconds: -5)),
                icon: const Icon(Icons.replay_5_rounded),
              ),
              IconButton.filledTonal(
                tooltip: playing ? 'Pause' : 'Play',
                onPressed: playing ? _handler.pause : _handler.play,
                icon: Icon(
                  playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                ),
              ),
              IconButton(
                tooltip: 'Forward 5 seconds',
                onPressed: () => _nudge(const Duration(seconds: 5)),
                icon: const Icon(Icons.forward_5_rounded),
              ),
            ],
          ),
          const SizedBox(height: 12),

          _StepTile(
            number: 1,
            title: 'Select point A',
            done: a != null,
            active: step == 0,
            value: a,
            buttonLabel: a == null ? 'Select point A' : 'Set A again',
            onPressed: _selectA,
          ),
          const SizedBox(height: 10),
          _StepTile(
            number: 2,
            title: 'Select point B',
            done: b != null,
            active: step == 1,
            value: b,
            buttonLabel: b == null ? 'Select point B' : 'Set B again',
            onPressed: a == null ? null : _selectB,
          ),
          AnimatedSize(
            duration: const Duration(milliseconds: 200),
            child: _hint == null
                ? const SizedBox(width: double.infinity)
                : Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Text(
                      _hint!,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: scheme.error,
                      ),
                    ),
                  ),
          ),
          const SizedBox(height: 18),
          Row(
            children: [
              if (looping)
                Expanded(
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size.fromHeight(50),
                    ),
                    onPressed: _stop,
                    icon: const Icon(Icons.stop_rounded),
                    label: const Text('Stop repeat'),
                  ),
                )
              else if (a != null)
                Expanded(
                  child: OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size.fromHeight(50),
                    ),
                    onPressed: () => setState(() {
                      _a = null;
                      _b = null;
                      _hint = null;
                    }),
                    child: const Text('Start over'),
                  ),
                ),
              if (looping || a != null) const SizedBox(width: 12),
              Expanded(
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(50),
                  ),
                  onPressed: a != null && b != null ? _confirm : null,
                  icon: const Icon(Icons.check_rounded),
                  label: Text(
                    a != null && b != null
                        ? 'OK · loop ${(b - a).toTimestamp()}'
                        : 'OK',
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _StepTile extends StatelessWidget {
  const _StepTile({
    required this.number,
    required this.title,
    required this.done,
    required this.active,
    required this.value,
    required this.buttonLabel,
    required this.onPressed,
  });

  final int number;
  final String title;
  final bool done;
  final bool active;
  final Duration? value;
  final String buttonLabel;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final enabled = onPressed != null;
    return AnimatedOpacity(
      duration: const Duration(milliseconds: 200),
      opacity: enabled ? 1 : 0.45,
      child: GlassPanel(
        blur: false,
        radius: 20,
        tint: active ? scheme.primary.withValues(alpha: 0.12) : null,
        padding: const EdgeInsets.fromLTRB(12, 10, 10, 10),
        child: Row(
          children: [
            CircleAvatar(
              radius: 15,
              backgroundColor: done
                  ? scheme.primary
                  : scheme.onSurface.withValues(alpha: 0.12),
              foregroundColor: done ? scheme.onPrimary : scheme.onSurface,
              child: done
                  ? const Icon(Icons.check_rounded, size: 18)
                  : Text(
                      '$number',
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: theme.textTheme.titleSmall),
                  Text(
                    value == null ? 'Not set' : 'at ${value!.toTimestamp()}',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: value == null
                          ? scheme.onSurface.withValues(alpha: 0.55)
                          : scheme.primary,
                      fontWeight: value == null ? null : FontWeight.w700,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
            ),
            active
                ? FilledButton(onPressed: onPressed, child: Text(buttonLabel))
                : TextButton(onPressed: onPressed, child: Text(buttonLabel)),
          ],
        ),
      ),
    );
  }
}

class _PointMark extends StatelessWidget {
  const _PointMark({
    required this.left,
    required this.label,
    required this.color,
  });

  final double left;
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Positioned(
      left: left - 8,
      top: -6,
      child: IgnorePointer(
        child: Container(
          width: 16,
          height: 16,
          alignment: Alignment.center,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 9,
              fontWeight: FontWeight.w900,
              color:
                  ThemeData.estimateBrightnessForColor(color) == Brightness.dark
                  ? Colors.white
                  : Colors.black,
            ),
          ),
        ),
      ),
    );
  }
}
