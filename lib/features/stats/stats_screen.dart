import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/audio/audio_providers.dart';
import '../../core/database/database_providers.dart';
import '../../core/database/models.dart';
import '../../core/settings/app_settings.dart';
import '../../core/utils/duration_format.dart';
import '../../core/widgets/artwork.dart';
import '../../core/widgets/glass.dart';
import '../../core/widgets/ui_helpers.dart';
import '../../core/platform/native_bridge.dart';
import '../library/duplicates_page.dart';
import '../library/hidden_folders_page.dart';
import '../library/library_providers.dart';
import '../player/playback_actions.dart';
import '../player/widgets/audio_visualizer.dart';
import 'backup_actions.dart';
import 'charts_page.dart';
import 'developer_page.dart';
import 'history_page.dart';
import 'recap_page.dart';

/// Lifetime listening time including audio heard since the last DB write,
/// ticking every second while music plays.
final liveListeningTimeProvider = StreamProvider.autoDispose<Duration>((ref) {
  ref.watch(statsRevisionProvider);
  final recorder = ref.watch(statsRecorderProvider);
  final tracker = ref.watch(audioHandlerProvider).listeningTracker;
  return tracker.sessionTotalStream.map(
    (_) => recorder.lifetime + tracker.unflushedTime,
  );
});

class StatsScreen extends ConsumerWidget {
  const StatsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    return GlassPage(
      body: ListView(
        padding: EdgeInsets.only(bottom: shellBottomPadding(context)),
        children: [
          SafeArea(
            bottom: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 8),
              child: Text(
                'Stats & Settings',
                style: theme.textTheme.headlineMedium,
              ),
            ),
          ),
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 16),
            child: _ListeningCard(),
          ),
          const SizedBox(height: 12),
          const _InsightTiles(),
          const SectionHeader('Top tracks'),
          const _TopTracks(),
          const SectionHeader('Top artists'),
          const _TopArtists(),
          const SectionHeader('Appearance'),
          const _AppearanceSettings(),
          const SectionHeader('Library'),
          const _LibrarySettings(),
          const SectionHeader('Data'),
          const _DataSettings(),
        ],
      ),
    );
  }
}

/// Settings on their own page (opened from the Library menu).
class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    return GlassPage(
      appBar: AppBar(
        title: const Text('Settings'),
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
      ),
      body: ListView(
        padding: EdgeInsets.only(bottom: shellBottomPadding(context)),
        children: const [
          SectionHeader('Appearance'),
          _AppearanceSettings(),
          SectionHeader('Library'),
          _LibrarySettings(),
          SectionHeader('Data'),
          _DataSettings(),
        ],
      ),
    );
  }
}

class _ListeningCard extends ConsumerWidget {
  const _ListeningCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final total =
        ref.watch(liveListeningTimeProvider).value ??
        ref.watch(statsRecorderProvider).lifetime;
    final summary =
        ref.watch(listeningSummaryProvider).value ?? ListeningSummary.empty;
    final hours = total.inHours;
    final minutes = total.inMinutes.remainder(60);
    final seconds = total.inSeconds.remainder(60);
    final muted = scheme.onSurface.withValues(alpha: 0.65);

    return GlassPanel(
      radius: 32,
      blur: false,
      tint: scheme.primary.withValues(alpha: 0.12),
      padding: const EdgeInsets.all(22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: LinearGradient(
                    colors: [scheme.primary, scheme.tertiary],
                  ),
                ),
                child: Icon(
                  Icons.headphones_rounded,
                  color: scheme.onPrimary,
                  size: 20,
                ),
              ),
              const SizedBox(width: 12),
              Text(
                'Total listening time',
                style: theme.textTheme.titleSmall?.copyWith(color: muted),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: '$hours',
                  style: theme.textTheme.displayMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
                TextSpan(
                  text: 'h ',
                  style: theme.textTheme.titleLarge?.copyWith(color: muted),
                ),
                TextSpan(
                  text: '$minutes',
                  style: theme.textTheme.displayMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
                TextSpan(
                  text: 'm ',
                  style: theme.textTheme.titleLarge?.copyWith(color: muted),
                ),
                TextSpan(
                  text: '${seconds.toString().padLeft(2, '0')}s',
                  style: theme.textTheme.titleMedium?.copyWith(
                    color: scheme.primary,
                  ),
                ),
              ],
            ),
            style: const TextStyle(
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
          Text(
            '${summary.totalPlays} plays · ${summary.songsPlayed} different songs',
            style: theme.textTheme.bodySmall?.copyWith(color: muted),
          ),
          const SizedBox(height: 18),
          Row(
            children: [
              _MiniStat(
                label: 'Today',
                value: summary.today.toListeningTotal(),
              ),
              const SizedBox(width: 10),
              _MiniStat(
                label: 'Last 7 days',
                value: summary.thisWeek.toListeningTotal(),
              ),
              const SizedBox(width: 10),
              _MiniStat(
                label: 'Day streak',
                value: summary.streakDays == 1
                    ? '1 day'
                    : '${summary.streakDays} days',
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _MiniStat extends StatelessWidget {
  const _MiniStat({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Expanded(
      child: GlassPanel(
        blur: false,
        radius: 18,
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w800,
              ),
            ),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.labelSmall?.copyWith(
                color: theme.colorScheme.onSurface.withValues(alpha: 0.6),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TopTracks extends ConsumerWidget {
  const _TopTracks();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tracks = ref.watch(topTracksProvider).value ?? const <Song>[];
    final theme = Theme.of(context);
    final playback = ref.read(playbackActionsProvider);
    if (tracks.isEmpty) {
      return const _EmptyHint(
        'Your most played songs appear after 30 seconds of listening.',
      );
    }
    return _Card(
      children: [
        for (var i = 0; i < tracks.length; i++)
          ListTile(
            onTap: () => playback.playSongs(tracks, index: i),
            leading: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(
                  width: 22,
                  child: Text(
                    '${i + 1}',
                    style: theme.textTheme.titleSmall?.copyWith(
                      color: theme.colorScheme.primary,
                    ),
                  ),
                ),
                Artwork(path: tracks[i].artPath, size: 44, radius: 12),
              ],
            ),
            title: Text(
              tracks[i].title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            subtitle: Text(
              tracks[i].displayArtist,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            trailing: Text(
              tracks[i].playCount == 1
                  ? '1 play'
                  : '${tracks[i].playCount} plays',
              style: theme.textTheme.labelMedium,
            ),
          ),
      ],
    );
  }
}

class _TopArtists extends ConsumerWidget {
  const _TopArtists();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final artists = ref.watch(topArtistsProvider).value ?? const <TopArtist>[];
    final theme = Theme.of(context);
    if (artists.isEmpty) {
      return const _EmptyHint(
        'Listen to some music to see your favourite artists.',
      );
    }
    return _Card(
      children: [
        for (var i = 0; i < artists.length; i++)
          ListTile(
            leading: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(
                  width: 22,
                  child: Text(
                    '${i + 1}',
                    style: theme.textTheme.titleSmall?.copyWith(
                      color: theme.colorScheme.primary,
                    ),
                  ),
                ),
                Artwork(
                  path: artists[i].artPath,
                  size: 44,
                  circle: true,
                  icon: Icons.person_rounded,
                ),
              ],
            ),
            title: Text(
              artists[i].name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            subtitle: Text(
              '${artists[i].plays} plays · ${artists[i].listened.toListeningTotal()}',
            ),
          ),
      ],
    );
  }
}

class _AppearanceSettings extends ConsumerWidget {
  const _AppearanceSettings();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    final controller = ref.read(settingsProvider.notifier);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return _Card(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
      children: [
        Text('Theme', style: theme.textTheme.titleSmall),
        const SizedBox(height: 10),
        SizedBox(
          width: double.infinity,
          child: SegmentedButton<AppThemeMode>(
            showSelectedIcon: false,
            segments: [
              for (final m in AppThemeMode.values)
                ButtonSegment(value: m, label: Text(m.label)),
            ],
            selected: {settings.themeMode},
            onSelectionChanged: (s) => controller.setThemeMode(s.first),
          ),
        ),
        const SizedBox(height: 8),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Dynamic album art colour'),
          subtitle: const Text(
            'Tint the app with colours from the playing cover',
          ),
          value: settings.dynamicColor,
          onChanged: controller.setDynamicColor,
        ),
        Text(
          settings.dynamicColor
              ? 'Accent colour (used when a song has no art)'
              : 'Accent colour',
          style: theme.textTheme.titleSmall,
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            for (final color in accentPalette)
              Semantics(
                button: true,
                selected: settings.accent.toARGB32() == color.toARGB32(),
                label: 'Accent colour',
                child: GestureDetector(
                  onTap: () => controller.setAccent(color),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 200),
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: color,
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: settings.accent.toARGB32() == color.toARGB32()
                            ? scheme.onSurface
                            : Colors.transparent,
                        width: 3,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: color.withValues(alpha: 0.5),
                          blurRadius: 12,
                        ),
                      ],
                    ),
                    child: settings.accent.toARGB32() == color.toARGB32()
                        ? const Icon(
                            Icons.check_rounded,
                            color: Colors.white,
                            size: 20,
                          )
                        : null,
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 18),
        Text('Now Playing artwork', style: theme.textTheme.titleSmall),
        const SizedBox(height: 10),
        SizedBox(
          width: double.infinity,
          child: SegmentedButton<ArtStyle>(
            showSelectedIcon: false,
            segments: [
              for (final s in ArtStyle.values)
                ButtonSegment(value: s, label: Text(s.label)),
            ],
            selected: {settings.artStyle},
            onSelectionChanged: (s) => controller.setArtStyle(s.first),
          ),
        ),
        const SizedBox(height: 8),
        const _VisualizerSetting(),
      ],
    );
  }
}

class _VisualizerSetting extends ConsumerWidget {
  const _VisualizerSetting();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final enabled = ref.watch(settingsProvider.select((s) => s.visualizer));
    final android = NativeBridge.instance.isAndroid;
    final live = ref.watch(visualizerPermissionProvider).value ?? false;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Audio visualizer'),
          subtitle: Text(
            !enabled
                ? 'Moving bars on the Now Playing screen'
                : android && live
                ? 'Bars follow the real music'
                : 'Bars show a gentle animation',
          ),
          value: enabled,
          onChanged: (value) async {
            ref.read(settingsProvider.notifier).setVisualizer(value);
            if (value && android && !live) await _askForLiveBars(context, ref);
          },
        ),
        if (enabled && android && !live)
          TextButton.icon(
            onPressed: () => _askForLiveBars(context, ref),
            icon: const Icon(Icons.graphic_eq_rounded),
            label: const Text('Make the bars follow the real music'),
          ),
      ],
    );
  }

  static Future<void> _askForLiveBars(
    BuildContext context,
    WidgetRef ref,
  ) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Follow the real music?'),
        content: const Text(
          'Android only lets apps read the audio levels of their own playback '
          'with the microphone permission. PlaySir never records or listens to '
          'the microphone; without it the bars show a gentle animation instead.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Keep animation'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Allow'),
          ),
        ],
      ),
    );
    if (ok == true) await requestVisualizerPermission(ref);
  }
}

/// Recap, charts and history shortcuts under the listening card.
class _InsightTiles extends StatelessWidget {
  const _InsightTiles();

  @override
  Widget build(BuildContext context) {
    void open(Widget page) => Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => page));
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Row(
        children: [
          _InsightTile(
            icon: Icons.auto_awesome_rounded,
            label: 'Year recap',
            onTap: () => open(const RecapPage()),
          ),
          const SizedBox(width: 10),
          _InsightTile(
            icon: Icons.insights_rounded,
            label: 'Charts',
            onTap: () => open(const ChartsPage()),
          ),
          const SizedBox(width: 10),
          _InsightTile(
            icon: Icons.history_rounded,
            label: 'History',
            onTap: () => open(const HistoryPage()),
          ),
        ],
      ),
    );
  }
}

class _InsightTile extends StatelessWidget {
  const _InsightTile({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Expanded(
      child: GlassPanel(
        blur: false,
        radius: 20,
        onTap: onTap,
        padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 8),
        child: Column(
          children: [
            Icon(icon, color: theme.colorScheme.primary),
            const SizedBox(height: 6),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.labelLarge,
            ),
          ],
        ),
      ),
    );
  }
}

class _LibrarySettings extends ConsumerWidget {
  const _LibrarySettings();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    final scan = ref.watch(scanControllerProvider);
    final songCount = ref.watch(librarySongsProvider).value?.length ?? 0;
    final allCount = ref.watch(allSongsProvider).value?.length ?? 0;
    final hidden = allCount - songCount;

    return _Card(
      children: [
        SwitchListTile(
          secondary: const Icon(Icons.timer_off_outlined),
          title: const Text('Hide short clips'),
          subtitle: Text(
            'Skip audio under 15 seconds (ringtones, voice notes)'
            '${settings.hideShortClips && hidden > 0 ? ' · $hidden hidden' : ''}',
          ),
          value: settings.hideShortClips,
          onChanged: ref.read(settingsProvider.notifier).setHideShortClips,
        ),
        ListTile(
          leading: const Icon(Icons.folder_off_outlined),
          title: const Text('Folders in library'),
          subtitle: Text(
            settings.hiddenFolders.isEmpty
                ? 'Hide folders like voice notes or call recordings'
                : '${settings.hiddenFolders.length} hidden',
          ),
          trailing: const Icon(Icons.chevron_right_rounded),
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => const HiddenFoldersPage()),
          ),
        ),
        ListTile(
          leading: const Icon(Icons.copy_all_rounded),
          title: const Text('Find duplicate songs'),
          subtitle: const Text('The same song saved more than once'),
          trailing: const Icon(Icons.chevron_right_rounded),
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => const DuplicatesPage()),
          ),
        ),
        ListTile(
          leading: const Icon(Icons.refresh_rounded),
          title: const Text('Rescan library'),
          subtitle: Text(
            scan.scanning
                ? 'Scanning… ${scan.done}/${scan.total}'
                : '$songCount songs in library',
          ),
          trailing: scan.scanning
              ? const SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : null,
          onTap: scan.scanning
              ? null
              : () async {
                  final s = await ref
                      .read(scanControllerProvider.notifier)
                      .rescan();
                  if (s != null && context.mounted) {
                    showToast(
                      context,
                      'Found ${s.total} files · ${s.added} new · ${s.removed} removed',
                    );
                  }
                },
        ),
      ],
    );
  }
}

class _DataSettings extends ConsumerWidget {
  const _DataSettings();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    return _Card(
      children: [
        ListTile(
          leading: const Icon(Icons.backup_outlined),
          title: const Text('Back up'),
          subtitle: const Text(
            'Playlists, favourites, stats and settings in one file',
          ),
          onTap: () => exportBackup(context, ref),
        ),
        ListTile(
          leading: const Icon(Icons.settings_backup_restore_rounded),
          title: const Text('Restore from backup'),
          subtitle: const Text('Merge a PlaySir backup into this phone'),
          onTap: () => restoreBackup(context, ref),
        ),
        ListTile(
          leading: Icon(Icons.restart_alt_rounded, color: scheme.error),
          title: Text(
            'Reset listening stats',
            style: TextStyle(color: scheme.error),
          ),
          subtitle: const Text('Play counts, listening time and history'),
          onTap: () async {
            final ok = await confirmDialog(
              context,
              title: 'Reset all stats?',
              message:
                  'Play counts, total listening time and history will be '
                  'erased. Favorites and playlists are kept.',
              confirmLabel: 'Reset',
            );
            if (!ok) return;
            await ref.read(audioHandlerProvider).listeningTracker.flush();
            await ref.read(songRepositoryProvider).resetStatistics();
            ref.read(statsRecorderProvider).resetLifetime();
            ref.read(statsRevisionProvider.notifier).bump();
            if (context.mounted) showToast(context, 'Stats reset');
          },
        ),
        const DeveloperTile(),
        const ListTile(
          leading: Icon(Icons.info_outline_rounded),
          title: Text('PlaySir'),
          subtitle: Text('Version 1.0.0 · Offline music player'),
        ),
      ],
    );
  }
}

class _Card extends StatelessWidget {
  const _Card({required this.children, this.padding});

  final List<Widget> children;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) {
    return GlassPanel(
      blur: false,
      margin: const EdgeInsets.symmetric(horizontal: 16),
      padding: padding ?? const EdgeInsets.symmetric(vertical: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: children,
      ),
    );
  }
}

class _EmptyHint extends StatelessWidget {
  const _EmptyHint(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return GlassPanel(
      blur: false,
      margin: const EdgeInsets.symmetric(horizontal: 16),
      padding: const EdgeInsets.all(18),
      child: Row(
        children: [
          Icon(Icons.insights_rounded, color: theme.colorScheme.primary),
          const SizedBox(width: 12),
          Expanded(child: Text(text, style: theme.textTheme.bodyMedium)),
        ],
      ),
    );
  }
}
