import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/database/database_providers.dart';
import '../../core/database/models.dart';
import '../../core/widgets/artwork.dart';
import '../../core/widgets/glass.dart';
import '../../core/widgets/ui_helpers.dart';
import '../library/library_providers.dart';
import '../player/playback_actions.dart';

const _historyPageSize = 200;

/// How many history rows to load; grows as the user scrolls.
class _HistoryLimit extends Notifier<int> {
  @override
  int build() => _historyPageSize;

  void more() => state += _historyPageSize;
}

final _historyLimitProvider = NotifierProvider.autoDispose<_HistoryLimit, int>(
  _HistoryLimit.new,
);

final historyProvider = FutureProvider.autoDispose<List<HistoryEntry>>((ref) {
  ref.watch(statsRevisionProvider);
  ref.watch(libraryRevisionProvider);
  final limit = ref.watch(_historyLimitProvider);
  return ref.watch(songRepositoryProvider).history(limit: limit);
});

const _weekdays = [
  'Monday',
  'Tuesday',
  'Wednesday',
  'Thursday',
  'Friday',
  'Saturday',
  'Sunday',
];
const _months = [
  'January',
  'February',
  'March',
  'April',
  'May',
  'June',
  'July',
  'August',
  'September',
  'October',
  'November',
  'December',
];

/// "Today", "Yesterday", "Monday", or "12 March 2025" for older days.
String historyDayLabel(DateTime day, DateTime now) {
  final today = DateTime(now.year, now.month, now.day);
  final d = DateTime(day.year, day.month, day.day);
  // Rounded hours, so a daylight-saving day of 23 or 25 hours still counts as one.
  final days = (today.difference(d).inHours / 24).round();
  if (days == 0) return 'Today';
  if (days == 1) return 'Yesterday';
  if (days > 1 && days < 7) return _weekdays[d.weekday - 1];
  final year = d.year == now.year ? '' : ' ${d.year}';
  return '${d.day} ${_months[d.month - 1]}$year';
}

String _clock(DateTime t) {
  final h = t.hour % 12 == 0 ? 12 : t.hour % 12;
  return '$h:${t.minute.toString().padLeft(2, '0')} ${t.hour < 12 ? 'AM' : 'PM'}';
}

/// Every counted play, newest first, grouped by day.
class HistoryPage extends ConsumerStatefulWidget {
  const HistoryPage({super.key});

  @override
  ConsumerState<HistoryPage> createState() => _HistoryPageState();
}

class _HistoryPageState extends ConsumerState<HistoryPage> {
  /// Swiped-away rows, hidden at once while the list reloads.
  final Set<int> _removed = {};

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final history = ref.watch(historyProvider);
    final entries = [
      for (final e in history.value ?? const <HistoryEntry>[])
        if (!_removed.contains(e.id)) e,
    ];
    final limit = ref.watch(_historyLimitProvider);
    final songsById = ref.watch(songsByIdProvider);
    final playback = ref.read(playbackActionsProvider);
    final repo = ref.read(songRepositoryProvider);
    final now = DateTime.now();

    // Flatten into day headers + entries.
    final rows = <Object>[];
    String? lastDay;
    for (final e in entries) {
      final label = historyDayLabel(e.playedAt, now);
      if (label != lastDay) {
        rows.add(label);
        lastDay = label;
      }
      rows.add(e);
    }
    final canLoadMore = (history.value?.length ?? 0) >= limit;

    Future<void> play(HistoryEntry entry) async {
      // Queue the day's songs that are still in the library, starting here.
      final day = historyDayLabel(entry.playedAt, now);
      final sameDay = entries.where(
        (e) => historyDayLabel(e.playedAt, now) == day,
      );
      final songs = <Song>[];
      var index = 0;
      for (final e in sameDay) {
        final song = e.songId == null ? null : songsById[e.songId];
        if (song == null) continue;
        if (identical(e, entry)) index = songs.length;
        songs.add(song);
      }
      if (songs.isEmpty) {
        showToast(context, 'This song is no longer in your library');
        return;
      }
      await playback.playSongs(songs, index: index);
    }

    return GlassPage(
      appBar: AppBar(
        title: const Text('Listening history'),
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        actions: [
          if (entries.isNotEmpty)
            IconButton(
              tooltip: 'Clear history',
              icon: const Icon(Icons.delete_sweep_outlined),
              onPressed: () async {
                final ok = await confirmDialog(
                  context,
                  title: 'Clear listening history?',
                  message:
                      'The list of past plays is erased. Play counts, '
                      'listening time and your recap stay.',
                  confirmLabel: 'Clear',
                );
                if (!ok) return;
                await repo.clearHistory();
                ref.read(statsRevisionProvider.notifier).bump();
                if (context.mounted) showToast(context, 'History cleared');
              },
            ),
        ],
      ),
      body: history.isLoading && entries.isEmpty
          ? const Center(child: CircularProgressIndicator())
          : entries.isEmpty
          ? const GlassMessage(
              icon: Icons.history_rounded,
              title: 'No history yet',
              message:
                  'Songs you listen to for 30 seconds or more show up here.',
            )
          : ListView.builder(
              padding: EdgeInsets.only(bottom: shellBottomPadding(context)),
              itemCount: rows.length + (canLoadMore ? 1 : 0),
              itemBuilder: (context, i) {
                if (i == rows.length) {
                  return Padding(
                    padding: const EdgeInsets.all(16),
                    child: Center(
                      child: TextButton.icon(
                        onPressed: ref
                            .read(_historyLimitProvider.notifier)
                            .more,
                        icon: const Icon(Icons.expand_more_rounded),
                        label: const Text('Show older plays'),
                      ),
                    ),
                  );
                }
                final row = rows[i];
                if (row is String) {
                  return SectionHeader(
                    row,
                    padding: const EdgeInsets.fromLTRB(20, 18, 12, 6),
                  );
                }
                final entry = row as HistoryEntry;
                final available = entry.songId != null;
                return Dismissible(
                  key: ValueKey('history-${entry.id}'),
                  direction: DismissDirection.endToStart,
                  background: Container(
                    alignment: Alignment.centerRight,
                    padding: const EdgeInsets.only(right: 24),
                    color: theme.colorScheme.error.withValues(alpha: 0.18),
                    child: Icon(
                      Icons.delete_outline_rounded,
                      color: theme.colorScheme.error,
                    ),
                  ),
                  onDismissed: (_) async {
                    setState(() => _removed.add(entry.id));
                    await repo.removeHistoryEntry(entry.id);
                    ref.read(statsRevisionProvider.notifier).bump();
                  },
                  child: ListTile(
                    onTap: () => play(entry),
                    leading: Opacity(
                      opacity: available ? 1 : 0.45,
                      child: Artwork(path: entry.artPath, size: 46, radius: 12),
                    ),
                    title: Text(
                      entry.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: available
                          ? null
                          : TextStyle(
                              color: theme.colorScheme.onSurface.withValues(
                                alpha: 0.5,
                              ),
                            ),
                    ),
                    subtitle: Text(
                      available
                          ? entry.displayArtist
                          : '${entry.displayArtist} · removed',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    trailing: Text(
                      _clock(entry.playedAt),
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: theme.colorScheme.onSurface.withValues(
                          alpha: 0.6,
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
    );
  }
}
