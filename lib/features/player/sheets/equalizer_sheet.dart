import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio/just_audio.dart';

import '../../../core/audio/audio_providers.dart';
import '../../../core/audio/equalizer_controller.dart';
import '../../../core/widgets/glass.dart';

Future<void> showEqualizerSheet(BuildContext context) =>
    showGlassSheet<void>(context, builder: (_) => const EqualizerSheet());

class EqualizerSheet extends ConsumerWidget {
  const EqualizerSheet({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final eq = ref.watch(equalizerProvider);
    final equalizer = ref.watch(audioHandlerProvider).equalizer;

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text('Equalizer', style: theme.textTheme.titleLarge),
              ),
              if (eq.available)
                Switch(
                  value: eq.enabled,
                  onChanged: ref.read(equalizerProvider.notifier).setEnabled,
                ),
            ],
          ),
          const SizedBox(height: 12),
          if (!eq.available || equalizer == null)
            const GlassMessage(
              icon: Icons.graphic_eq_rounded,
              title: 'Not available on this device',
              message:
                  'The built-in equalizer uses Android audio effects. '
                  'On iOS, use Settings › Music › EQ.',
            )
          else
            FutureBuilder<AndroidEqualizerParameters>(
              future: equalizer.parameters,
              builder: (context, snapshot) {
                final params = snapshot.data;
                if (params == null) {
                  return const GlassMessage(
                    icon: Icons.graphic_eq_rounded,
                    title: 'Start playing a song',
                    message: 'The equalizer bands load once audio is playing.',
                  );
                }
                return _EqualizerBands(params: params, state: eq);
              },
            ),
        ],
      ),
    );
  }
}

class _EqualizerBands extends ConsumerWidget {
  const _EqualizerBands({required this.params, required this.state});

  final AndroidEqualizerParameters params;
  final EqualizerState state;

  String _freq(double hz) => hz >= 1000
      ? '${(hz / 1000).toStringAsFixed(hz >= 10000 ? 0 : 1)}k'
      : '${hz.round()}';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final controller = ref.read(equalizerProvider.notifier);
    final labelStyle = theme.textTheme.labelSmall?.copyWith(
      color: theme.colorScheme.onSurface.withValues(alpha: 0.7),
    );

    return Opacity(
      opacity: state.enabled ? 1 : 0.5,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            height: 40,
            child: ListView(
              scrollDirection: Axis.horizontal,
              children: [
                for (final name in [
                  ...equalizerPresets.keys,
                  if (state.preset == 'Custom') 'Custom',
                ])
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      label: Text(name),
                      selected: state.preset == name,
                      onSelected: name == 'Custom'
                          ? null
                          : (_) => controller.applyPreset(params, name),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          GlassPanel(
            blur: false,
            padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 6),
            child: SizedBox(
              height: 220,
              child: Row(
                children: [
                  for (final band in params.bands)
                    Expanded(
                      child: StreamBuilder<double>(
                        stream: band.gainStream,
                        initialData: band.gain,
                        builder: (context, snap) {
                          final gain = snap.data ?? 0;
                          return Column(
                            children: [
                              Text(
                                '${gain >= 0 ? '+' : ''}${gain.toStringAsFixed(1)}',
                                style: labelStyle,
                              ),
                              Expanded(
                                child: RotatedBox(
                                  quarterTurns: 3,
                                  child: Slider(
                                    value: gain.clamp(
                                      params.minDecibels,
                                      params.maxDecibels,
                                    ),
                                    min: params.minDecibels,
                                    max: params.maxDecibels,
                                    onChanged: state.enabled
                                        ? (v) => controller.setBandGain(
                                            params,
                                            band.index,
                                            v,
                                          )
                                        : null,
                                  ),
                                ),
                              ),
                              Text(
                                '${_freq(band.centerFrequency)}Hz',
                                style: labelStyle,
                              ),
                            ],
                          );
                        },
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          Text('Volume boost', style: theme.textTheme.titleSmall),
          Row(
            children: [
              const Icon(Icons.volume_down_rounded),
              Expanded(
                child: Slider(
                  value: state.boost,
                  max: 10,
                  divisions: 20,
                  label: '+${state.boost.toStringAsFixed(1)} dB',
                  onChanged: controller.setBoost,
                ),
              ),
              const Icon(Icons.volume_up_rounded),
            ],
          ),
        ],
      ),
    );
  }
}
