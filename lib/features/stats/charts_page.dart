import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/database/database_providers.dart';
import '../../core/database/song_repository.dart';
import '../../core/utils/duration_format.dart';
import '../../core/widgets/glass.dart';
import '../../core/widgets/ui_helpers.dart';

final hourlyListeningProvider =
    FutureProvider.autoDispose<Map<(int, int), Duration>>((ref) {
      ref.watch(statsRevisionProvider);
      return ref.watch(songRepositoryProvider).hourlyListening();
    });

/// Daily listening for an inclusive date range, keyed by [SongRepository.dayKey].
final dailyListeningProvider = FutureProvider.autoDispose
    .family<Map<String, Duration>, (DateTime, DateTime)>((ref, range) {
      ref.watch(statsRevisionProvider);
      return ref
          .watch(songRepositoryProvider)
          .dailyListening(range.$1, range.$2);
    });

const _shortWeekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
const _monthNames = [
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

/// "7 AM", "12 PM", "11 PM".
String hourLabel(int hour) {
  final h = hour % 12 == 0 ? 12 : hour % 12;
  return '$h ${hour < 12 ? 'AM' : 'PM'}';
}

/// "45 min", "2h 05m": short form for chart labels.
String _minutes(Duration d) =>
    d.inMinutes < 60 ? '${d.inMinutes} min' : d.toListeningTotal();

/// When and how much you listen: the last 30 days, a month calendar and a
/// weekday × hour heatmap.
class ChartsPage extends StatelessWidget {
  const ChartsPage({super.key});

  @override
  Widget build(BuildContext context) {
    return GlassPage(
      appBar: AppBar(
        title: const Text('Listening charts'),
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
      ),
      body: ListView(
        padding: EdgeInsets.only(bottom: shellBottomPadding(context)),
        children: const [
          SectionHeader(
            'Last 30 days',
            padding: EdgeInsets.fromLTRB(20, 8, 12, 8),
          ),
          _Last30Days(),
          SectionHeader('Calendar'),
          _MonthCalendar(),
          SectionHeader('When you listen'),
          _Heatmap(),
        ],
      ),
    );
  }
}

class _ChartCard extends StatelessWidget {
  const _ChartCard({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => GlassPanel(
    blur: false,
    margin: const EdgeInsets.symmetric(horizontal: 16),
    padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
    child: child,
  );
}

class _Stat extends StatelessWidget {
  const _Stat(this.value, this.label);

  final String value;
  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Expanded(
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
            style: theme.textTheme.labelSmall?.copyWith(
              color: theme.colorScheme.onSurface.withValues(alpha: 0.6),
            ),
          ),
        ],
      ),
    );
  }
}

// -----------------------------------------------------------------------------
// Last 30 days
// -----------------------------------------------------------------------------

class _Last30Days extends ConsumerStatefulWidget {
  const _Last30Days();

  @override
  ConsumerState<_Last30Days> createState() => _Last30DaysState();
}

class _Last30DaysState extends ConsumerState<_Last30Days> {
  late final DateTime _today = _dateOnly(DateTime.now());
  late final DateTime _from = DateTime(
    _today.year,
    _today.month,
    _today.day - 29,
  );
  int? _selected;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final data =
        ref.watch(dailyListeningProvider((_from, _today))).value ?? const {};
    final days = [
      for (var i = 0; i < 30; i++)
        DateTime(_from.year, _from.month, _from.day + i),
    ];
    final values = [
      for (final d in days) data[SongRepository.dayKey(d)] ?? Duration.zero,
    ];
    final total = values.fold(Duration.zero, (a, b) => a + b);
    final maxMs = values.map((v) => v.inMilliseconds).fold(0, math.max);
    final active = values.where((v) => v > Duration.zero).length;
    final selected = _selected;

    return _ChartCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              _Stat(total.toListeningTotal(), 'Total'),
              _Stat(_minutes(total ~/ 30), 'Daily average'),
              _Stat('$active / 30', 'Days listened'),
            ],
          ),
          const SizedBox(height: 16),
          SizedBox(
            height: 120,
            child: LayoutBuilder(
              builder: (context, constraints) => GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapDown: (d) =>
                    _select(d.localPosition.dx, constraints.maxWidth),
                onHorizontalDragUpdate: (d) =>
                    _select(d.localPosition.dx, constraints.maxWidth),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    for (var i = 0; i < 30; i++)
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 1.5),
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 350),
                            curve: Curves.easeOutCubic,
                            height: maxMs == 0
                                ? 3
                                : math.max(
                                    3,
                                    120 * values[i].inMilliseconds / maxMs,
                                  ),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(4),
                              gradient: values[i] == Duration.zero
                                  ? null
                                  : LinearGradient(
                                      begin: Alignment.bottomCenter,
                                      end: Alignment.topCenter,
                                      colors: [
                                        scheme.primary.withValues(
                                          alpha:
                                              selected == null || selected == i
                                              ? 1
                                              : 0.45,
                                        ),
                                        scheme.tertiary.withValues(
                                          alpha:
                                              selected == null || selected == i
                                              ? 1
                                              : 0.45,
                                        ),
                                      ],
                                    ),
                              color: values[i] == Duration.zero
                                  ? scheme.onSurface.withValues(alpha: 0.1)
                                  : null,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Text(_shortDate(days.first), style: theme.textTheme.labelSmall),
              const Spacer(),
              Text('Today', style: theme.textTheme.labelSmall),
            ],
          ),
          AnimatedSize(
            duration: const Duration(milliseconds: 200),
            child: selected == null
                ? const SizedBox(width: double.infinity)
                : Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      '${_shortWeekdays[days[selected].weekday - 1]} '
                      '${_shortDate(days[selected])} · ${_minutes(values[selected])}',
                      style: theme.textTheme.titleSmall?.copyWith(
                        color: scheme.primary,
                      ),
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  void _select(double dx, double width) {
    if (width <= 0) return;
    final i = ((dx / width) * 30).floor().clamp(0, 29);
    if (i != _selected) setState(() => _selected = i);
  }
}

DateTime _dateOnly(DateTime t) => DateTime(t.year, t.month, t.day);

String _shortDate(DateTime d) =>
    '${d.day} ${_monthNames[d.month - 1].substring(0, 3)}';

// -----------------------------------------------------------------------------
// Month calendar
// -----------------------------------------------------------------------------

class _MonthCalendar extends ConsumerStatefulWidget {
  const _MonthCalendar();

  @override
  ConsumerState<_MonthCalendar> createState() => _MonthCalendarState();
}

class _MonthCalendarState extends ConsumerState<_MonthCalendar> {
  late DateTime _month = DateTime(DateTime.now().year, DateTime.now().month);
  DateTime? _selected;

  void _shift(int months) => setState(() {
    _month = DateTime(_month.year, _month.month + months);
    _selected = null;
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final now = DateTime.now();
    final first = _month;
    final last = DateTime(_month.year, _month.month + 1, 0);
    final data =
        ref.watch(dailyListeningProvider((first, last))).value ?? const {};
    final values = {
      for (var d = 1; d <= last.day; d++)
        d:
            data[SongRepository.dayKey(DateTime(first.year, first.month, d))] ??
            Duration.zero,
    };
    final total = values.values.fold(Duration.zero, (a, b) => a + b);
    final maxMs = values.values.map((v) => v.inMilliseconds).fold(0, math.max);
    final leading = first.weekday - 1; // Monday-first grid.
    final isCurrentMonth = first.year == now.year && first.month == now.month;
    final selected = _selected;

    return _ChartCard(
      child: Column(
        children: [
          Row(
            children: [
              IconButton(
                tooltip: 'Previous month',
                onPressed: () => _shift(-1),
                icon: const Icon(Icons.chevron_left_rounded),
              ),
              Expanded(
                child: Column(
                  children: [
                    Text(
                      '${_monthNames[first.month - 1]} ${first.year}',
                      style: theme.textTheme.titleMedium,
                    ),
                    Text(
                      total == Duration.zero
                          ? 'No listening'
                          : total.toListeningTotal(),
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: scheme.onSurface.withValues(alpha: 0.6),
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Next month',
                onPressed: isCurrentMonth ? null : () => _shift(1),
                icon: const Icon(Icons.chevron_right_rounded),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              for (final w in _shortWeekdays)
                Expanded(
                  child: Center(
                    child: Text(
                      w.substring(0, 1),
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: scheme.onSurface.withValues(alpha: 0.55),
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 6),
          GridView.count(
            crossAxisCount: 7,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 5,
            crossAxisSpacing: 5,
            children: [
              for (var i = 0; i < leading; i++) const SizedBox.shrink(),
              for (var d = 1; d <= last.day; d++)
                _DayCell(
                  day: d,
                  intensity: maxMs == 0 ? 0 : values[d]!.inMilliseconds / maxMs,
                  isToday: isCurrentMonth && d == now.day,
                  isFuture: DateTime(first.year, first.month, d).isAfter(now),
                  isSelected: selected?.day == d,
                  onTap: () => setState(
                    () => _selected = DateTime(first.year, first.month, d),
                  ),
                ),
            ],
          ),
          AnimatedSize(
            duration: const Duration(milliseconds: 200),
            child: selected == null
                ? const SizedBox(width: double.infinity)
                : Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Text(
                      '${_shortWeekdays[selected.weekday - 1]} ${_shortDate(selected)} · '
                      '${values[selected.day] == Duration.zero ? 'No listening' : _minutes(values[selected.day]!)}',
                      style: theme.textTheme.titleSmall?.copyWith(
                        color: scheme.primary,
                      ),
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

class _DayCell extends StatelessWidget {
  const _DayCell({
    required this.day,
    required this.intensity,
    required this.isToday,
    required this.isFuture,
    required this.isSelected,
    required this.onTap,
  });

  final int day;
  final double intensity;
  final bool isToday;
  final bool isFuture;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final heard = intensity > 0;
    // Visible floor so even a short day reads as "listened".
    final alpha = heard ? 0.25 + 0.75 * intensity : 0.06;
    return GestureDetector(
      onTap: isFuture ? null : onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 250),
        decoration: BoxDecoration(
          color: heard
              ? scheme.primary.withValues(alpha: alpha)
              : scheme.onSurface.withValues(alpha: alpha),
          borderRadius: BorderRadius.circular(10),
          border: isSelected || isToday
              ? Border.all(
                  color: isSelected ? scheme.onSurface : scheme.primary,
                  width: 2,
                )
              : null,
        ),
        alignment: Alignment.center,
        child: Text(
          '$day',
          style: TextStyle(
            fontSize: 12,
            fontWeight: heard ? FontWeight.w700 : FontWeight.w500,
            color: heard && intensity > 0.45
                ? scheme.onPrimary
                : scheme.onSurface.withValues(alpha: isFuture ? 0.3 : 0.8),
          ),
        ),
      ),
    );
  }
}

// -----------------------------------------------------------------------------
// Weekday × hour heatmap
// -----------------------------------------------------------------------------

class _Heatmap extends ConsumerWidget {
  const _Heatmap();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final data = ref.watch(hourlyListeningProvider).value ?? const {};
    final maxMs = data.values.map((v) => v.inMilliseconds).fold(0, math.max);
    final muted = scheme.onSurface.withValues(alpha: 0.55);

    if (maxMs == 0) {
      return _ChartCard(
        child: Row(
          children: [
            Icon(Icons.schedule_rounded, color: scheme.primary),
            const SizedBox(width: 12),
            const Expanded(
              child: Text(
                'Listen for a while and your favourite times of day appear here.',
              ),
            ),
          ],
        ),
      );
    }

    // Peak hour and day.
    final byHour = List<int>.filled(24, 0);
    final byDay = List<int>.filled(7, 0);
    data.forEach((key, value) {
      byHour[key.$2] += value.inMilliseconds;
      byDay[key.$1 - 1] += value.inMilliseconds;
    });
    var peakHour = 0, peakDay = 0;
    for (var h = 1; h < 24; h++) {
      if (byHour[h] > byHour[peakHour]) peakHour = h;
    }
    for (var d = 1; d < 7; d++) {
      if (byDay[d] > byDay[peakDay]) peakDay = d;
    }

    return _ChartCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              _Stat(
                '${hourLabel(peakHour)}–${hourLabel((peakHour + 1) % 24)}',
                'Peak hour',
              ),
              _Stat(
                const [
                  'Mondays',
                  'Tuesdays',
                  'Wednesdays',
                  'Thursdays',
                  'Fridays',
                  'Saturdays',
                  'Sundays',
                ][peakDay],
                'Favourite day',
              ),
            ],
          ),
          const SizedBox(height: 14),
          for (var day = 1; day <= 7; day++)
            Padding(
              padding: const EdgeInsets.only(bottom: 3),
              child: Row(
                children: [
                  SizedBox(
                    width: 30,
                    child: Text(
                      _shortWeekdays[day - 1],
                      style: theme.textTheme.labelSmall?.copyWith(color: muted),
                    ),
                  ),
                  for (var hour = 0; hour < 24; hour++)
                    Expanded(
                      child: Tooltip(
                        message:
                            '${_shortWeekdays[day - 1]} ${hourLabel(hour)} · '
                            '${_minutes(data[(day, hour)] ?? Duration.zero)}',
                        child: AspectRatio(
                          aspectRatio: 1,
                          child: Container(
                            margin: const EdgeInsets.all(1),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(3),
                              color: _heatColor(
                                scheme,
                                (data[(day, hour)]?.inMilliseconds ?? 0) /
                                    maxMs,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          const SizedBox(height: 4),
          Row(
            children: [
              const SizedBox(width: 30),
              for (final h in const [0, 6, 12, 18])
                Expanded(
                  child: Text(
                    h == 0
                        ? '12a'
                        : h == 12
                        ? '12p'
                        : h < 12
                        ? '${h}a'
                        : '${h - 12}p',
                    style: theme.textTheme.labelSmall?.copyWith(color: muted),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              Text(
                'Less',
                style: theme.textTheme.labelSmall?.copyWith(color: muted),
              ),
              for (final v in const [0.0, 0.25, 0.5, 0.75, 1.0])
                Container(
                  width: 12,
                  height: 12,
                  margin: const EdgeInsets.symmetric(horizontal: 2),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(3),
                    color: _heatColor(scheme, v),
                  ),
                ),
              Text(
                'More',
                style: theme.textTheme.labelSmall?.copyWith(color: muted),
              ),
            ],
          ),
        ],
      ),
    );
  }

  static Color _heatColor(ColorScheme scheme, double v) => v <= 0
      ? scheme.onSurface.withValues(alpha: 0.06)
      : scheme.primary.withValues(alpha: 0.2 + 0.8 * v.clamp(0.0, 1.0));
}
