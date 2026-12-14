import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/audio/audio_providers.dart';
import '../../../core/audio/sleep_timer.dart';
import '../../../core/utils/duration_format.dart';
import '../../../core/widgets/glass.dart';
import '../../../core/widgets/ui_helpers.dart';

Future<void> showSleepTimerSheet(BuildContext context) =>
    showGlassSheet<void>(context, builder: (_) => const SleepTimerSheet());

class SleepTimerSheet extends ConsumerWidget {
  const SleepTimerSheet({super.key});

  static const List<int> presetMinutes = [15, 30, 45, 60];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final state =
        ref.watch(sleepTimerProvider).value ?? SleepTimerState.inactive;
    final timer = ref.read(audioHandlerProvider).sleepTimer;
    final hasQueue = ref.read(audioHandlerProvider).hasQueue;

    Future<void> start(Duration d) async {
      await timer.start(d);
      if (context.mounted) Navigator.of(context).pop();
    }

    Future<void> custom() async {
      final value = await showTextInputDialog(
        context,
        title: 'Custom timer',
        hint: 'Minutes (1-600)',
        confirmLabel: 'Start',
        keyboardType: TextInputType.number,
      );
      final minutes = int.tryParse(value ?? '');
      if (minutes == null || minutes < 1 || minutes > 600) return;
      await start(Duration(minutes: minutes));
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Sleep timer', style: theme.textTheme.titleLarge),
          const SizedBox(height: 4),
          Text(
            'Music fades out over the last 10 seconds, then pauses.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurface.withValues(alpha: 0.65),
            ),
          ),
          const SizedBox(height: 16),
          if (state.isActive) ...[
            GlassPanel(
              blur: false,
              padding: const EdgeInsets.all(20),
              child: Column(
                children: [
                  Icon(
                    Icons.bedtime_rounded,
                    color: theme.colorScheme.primary,
                    size: 32,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    state.mode == SleepTimerMode.endOfTrack
                        ? (state.remaining == null
                              ? 'End of track'
                              : state.remaining!.toCountdown())
                        : state.remaining?.toCountdown() ?? '',
                    style: theme.textTheme.displaySmall?.copyWith(
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  Text(
                    state.isFading
                        ? 'Fading out…'
                        : state.mode == SleepTimerMode.endOfTrack
                        ? 'Stops when this track ends'
                        : 'until playback pauses',
                    style: theme.textTheme.bodyMedium,
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      if (state.mode == SleepTimerMode.duration) ...[
                        Expanded(
                          child: GlassButton(
                            label: '+5 min',
                            icon: Icons.add_rounded,
                            expand: true,
                            onPressed: () => timer.start(
                              (state.remaining ?? Duration.zero) +
                                  const Duration(minutes: 5),
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                      ],
                      Expanded(
                        child: GlassButton(
                          label: 'Turn off',
                          icon: Icons.timer_off_rounded,
                          primary: true,
                          expand: true,
                          onPressed: timer.cancel,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
          ],
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              for (final m in presetMinutes)
                _TimerChip(
                  label: '$m min',
                  icon: Icons.timer_outlined,
                  onTap: () => start(Duration(minutes: m)),
                ),
              _TimerChip(
                label: 'End of track',
                icon: Icons.music_note_rounded,
                onTap: hasQueue
                    ? () async {
                        await timer.startEndOfTrack();
                        if (context.mounted) Navigator.of(context).pop();
                      }
                    : null,
              ),
              _TimerChip(
                label: 'Custom',
                icon: Icons.edit_rounded,
                onTap: custom,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _TimerChip extends StatelessWidget {
  const _TimerChip({
    required this.label,
    required this.icon,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final width = (MediaQuery.sizeOf(context).width - 40 - 20) / 3;
    return Opacity(
      opacity: onTap == null ? 0.4 : 1,
      child: GlassPanel(
        blur: false,
        radius: 20,
        width: width,
        height: 76,
        onTap: onTap,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 22, color: Theme.of(context).colorScheme.primary),
            const SizedBox(height: 6),
            Text(label, style: Theme.of(context).textTheme.labelLarge),
          ],
        ),
      ),
    );
  }
}
