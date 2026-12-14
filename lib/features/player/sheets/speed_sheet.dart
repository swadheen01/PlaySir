import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/audio/audio_providers.dart';
import '../../../core/widgets/glass.dart';

Future<void> showSpeedSheet(BuildContext context) =>
    showGlassSheet<void>(context, builder: (_) => const SpeedSheet());

String speedLabel(double speed) {
  final text = speed.toStringAsFixed(2);
  return '${text.endsWith('0') ? speed.toStringAsFixed(1) : text}x';
}

/// "+2", "-1.5", "0" semitones.
String pitchLabel(double semitones) {
  final rounded = (semitones * 2).round() / 2;
  if (rounded == 0) return '0';
  final text = rounded == rounded.roundToDouble()
      ? rounded.toStringAsFixed(0)
      : rounded.toStringAsFixed(1);
  return rounded > 0 ? '+$text' : text;
}

/// Playback speed, and on Android the pitch (key) independent of speed.
class SpeedSheet extends ConsumerWidget {
  const SpeedSheet({super.key});

  static const List<double> presets = [0.5, 0.75, 1.0, 1.25, 1.5, 2.0];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final speed = ref.watch(playbackSpeedProvider).value ?? 1.0;
    final pitch = ref.watch(pitchSemitonesProvider).value ?? 0.0;
    final handler = ref.read(audioHandlerProvider);
    final accent = theme.textTheme.headlineSmall?.copyWith(
      color: theme.colorScheme.primary,
    );

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Playback speed',
                  style: theme.textTheme.titleLarge,
                ),
              ),
              Text(speedLabel(speed), style: accent),
            ],
          ),
          const SizedBox(height: 12),
          Slider(
            value: speed.clamp(0.5, 2.0),
            min: 0.5,
            max: 2.0,
            divisions: 30,
            label: speedLabel(speed),
            onChanged: handler.setSpeed,
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final p in presets)
                ChoiceChip(
                  label: Text(speedLabel(p)),
                  selected: (speed - p).abs() < 0.01,
                  onSelected: (_) => handler.setSpeed(p),
                ),
            ],
          ),
          if (Platform.isAndroid) ...[
            const SizedBox(height: 28),
            Row(
              children: [
                Expanded(
                  child: Text('Pitch', style: theme.textTheme.titleLarge),
                ),
                Text('${pitchLabel(pitch)} st', style: accent),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              'Change the key without changing the speed. One step is a semitone.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurface.withValues(alpha: 0.65),
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                IconButton(
                  tooltip: 'Lower',
                  onPressed: pitch <= -6
                      ? null
                      : () => handler.setPitchSemitones(
                          (pitch - 1).roundToDouble(),
                        ),
                  icon: const Icon(Icons.remove_rounded),
                ),
                Expanded(
                  child: Slider(
                    value: pitch.clamp(-6.0, 6.0),
                    min: -6,
                    max: 6,
                    divisions: 24,
                    label: '${pitchLabel(pitch)} st',
                    onChanged: handler.setPitchSemitones,
                  ),
                ),
                IconButton(
                  tooltip: 'Higher',
                  onPressed: pitch >= 6
                      ? null
                      : () => handler.setPitchSemitones(
                          (pitch + 1).roundToDouble(),
                        ),
                  icon: const Icon(Icons.add_rounded),
                ),
              ],
            ),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                onPressed: pitch.abs() < 0.01
                    ? null
                    : () => handler.setPitchSemitones(0),
                icon: const Icon(Icons.restart_alt_rounded),
                label: const Text('Original key'),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
