import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/database/database_providers.dart';
import '../../core/database/models.dart';
import '../../core/platform/native_bridge.dart';
import '../../core/utils/duration_format.dart';
import '../../core/widgets/artwork.dart';
import '../../core/widgets/glass.dart';
import '../../core/widgets/ui_helpers.dart';
import '../library/library_providers.dart';
import '../player/playback_actions.dart';

final recapYearsProvider = FutureProvider.autoDispose<List<int>>((ref) {
  ref.watch(statsRevisionProvider);
  return ref.watch(songRepositoryProvider).recapYears();
});

final recapProvider = FutureProvider.autoDispose.family<YearRecap, int>((
  ref,
  year,
) {
  ref.watch(statsRevisionProvider);
  return ref.watch(songRepositoryProvider).recap(year);
});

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

String _thousands(int n) {
  final s = n.toString();
  final b = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) b.write(',');
    b.write(s[i]);
  }
  return b.toString();
}

/// "Your year in music": a shareable card of a year's listening.
class RecapPage extends ConsumerStatefulWidget {
  const RecapPage({super.key});

  @override
  ConsumerState<RecapPage> createState() => _RecapPageState();
}

class _RecapPageState extends ConsumerState<RecapPage> {
  final GlobalKey _cardKey = GlobalKey();
  int? _year;
  bool _busy = false;

  /// Renders the card to a PNG file in the temp folder.
  Future<File?> _renderCard() async {
    final boundary =
        _cardKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
    if (boundary == null) return null;
    final image = await boundary.toImage(pixelRatio: 3);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    if (bytes == null) return null;
    final dir = await getTemporaryDirectory();
    final file = File(p.join(dir.path, 'PlaySir-recap-$_year.png'));
    await file.writeAsBytes(bytes.buffer.asUint8List(), flush: true);
    return file;
  }

  Future<void> _share(YearRecap recap) async {
    final box = context.findRenderObject() as RenderBox?;
    setState(() => _busy = true);
    try {
      final file = await _renderCard();
      if (file == null) return;
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile(file.path, mimeType: 'image/png')],
          text:
              'My ${recap.year} in music: ${recap.listened.toListeningTotal()} '
              'of listening on PlaySir',
          sharePositionOrigin: box == null
              ? null
              : box.localToGlobal(Offset.zero) & box.size,
        ),
      );
    } catch (_) {
      if (mounted) showToast(context, "Couldn't share the recap");
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _save() async {
    setState(() => _busy = true);
    try {
      final file = await _renderCard();
      if (file == null) return;
      final where = await NativeBridge.instance.saveToDownloads(
        source: file.path,
        name: p.basename(file.path),
        mime: 'image/png',
      );
      if (mounted) showToast(context, 'Saved to $where');
    } catch (_) {
      if (mounted) showToast(context, "Couldn't save the image");
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final years = ref.watch(recapYearsProvider);
    final list = years.value ?? const <int>[];
    final year = _year != null && list.contains(_year)
        ? _year!
        : (list.isEmpty ? null : list.first);
    _year = year;
    final recap = year == null ? null : ref.watch(recapProvider(year));
    final data = recap?.value;

    return GlassPage(
      appBar: AppBar(
        title: const Text('Your year in music'),
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        actions: [
          if (data != null && !data.isEmpty) ...[
            if (NativeBridge.instance.isAndroid)
              IconButton(
                tooltip: 'Save image',
                onPressed: _busy ? null : _save,
                icon: const Icon(Icons.download_rounded),
              ),
            IconButton(
              tooltip: 'Share',
              onPressed: _busy ? null : () => _share(data),
              icon: const Icon(Icons.ios_share_rounded),
            ),
          ],
        ],
      ),
      body: years.isLoading && list.isEmpty
          ? const Center(child: CircularProgressIndicator())
          : year == null
          ? const GlassMessage(
              icon: Icons.auto_awesome_rounded,
              title: 'Nothing to recap yet',
              message:
                  'Listen to some music and your year in review builds up here.',
            )
          : ListView(
              padding: EdgeInsets.fromLTRB(
                16,
                4,
                16,
                shellBottomPadding(context),
              ),
              children: [
                if (list.length > 1)
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        for (final y in list)
                          Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: ChoiceChip(
                              label: Text('$y'),
                              selected: y == year,
                              onSelected: (_) => setState(() => _year = y),
                            ),
                          ),
                      ],
                    ),
                  ),
                const SizedBox(height: 12),
                if (data == null)
                  const Padding(
                    padding: EdgeInsets.all(48),
                    child: Center(child: CircularProgressIndicator()),
                  )
                else if (data.isEmpty)
                  GlassMessage(
                    icon: Icons.music_off_rounded,
                    title: 'No listening in $year',
                    message: 'Pick another year above.',
                  )
                else ...[
                  RepaintBoundary(
                    key: _cardKey,
                    child: RecapCard(recap: data),
                  ),
                  const SizedBox(height: 16),
                  _TopSongsList(recap: data),
                ],
              ],
            ),
    );
  }
}

/// The shareable card. Fixed dark colours so the image looks the same in
/// light and dark mode.
class RecapCard extends StatelessWidget {
  const RecapCard({super.key, required this.recap});

  final YearRecap recap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    const white = Colors.white;
    final dim = white.withValues(alpha: 0.7);
    final accent = Color.lerp(scheme.primary, white, 0.35)!;
    final topSong = recap.topSongs.isEmpty ? null : recap.topSongs.first;
    final topArtist = recap.topArtists.isEmpty ? null : recap.topArtists.first;
    final minutes = recap.listened.inMinutes;

    TextStyle style(
      double size, {
      FontWeight weight = FontWeight.w600,
      Color color = white,
    }) => TextStyle(
      fontSize: size,
      fontWeight: weight,
      color: color,
      height: 1.15,
    );

    Widget label(String text) => Text(
      text.toUpperCase(),
      style: style(
        11,
        weight: FontWeight.w700,
        color: dim,
      ).copyWith(letterSpacing: 1.4),
    );

    return ClipRRect(
      borderRadius: BorderRadius.circular(32),
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              Color.lerp(scheme.primary, Colors.black, 0.25)!,
              Color.lerp(scheme.tertiary, const Color(0xFF140A2E), 0.55)!,
              const Color(0xFF0B0716),
            ],
            stops: const [0, 0.55, 1],
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(22, 22, 22, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.graphic_eq_rounded, color: accent, size: 22),
                  const SizedBox(width: 8),
                  Text('PlaySir', style: style(15, weight: FontWeight.w800)),
                  const Spacer(),
                  Text(
                    '${recap.year} RECAP',
                    style: style(
                      12,
                      weight: FontWeight.w800,
                      color: accent,
                    ).copyWith(letterSpacing: 1.6),
                  ),
                ],
              ),
              const SizedBox(height: 26),
              label('Minutes listened'),
              const SizedBox(height: 4),
              Text(
                _thousands(minutes),
                style: style(56, weight: FontWeight.w900),
              ),
              Text(
                '${recap.listened.toListeningTotal()} · ${_thousands(recap.plays)} plays · '
                '${_thousands(recap.distinctSongs)} songs',
                style: style(13, color: dim),
              ),
              if (topSong != null) ...[
                const SizedBox(height: 24),
                label('Top song'),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Artwork(path: topSong.artPath, size: 64, radius: 14),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            topSong.name,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: style(19, weight: FontWeight.w800),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '${topSong.detail ?? ''} · ${topSong.plays} plays',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: style(13, color: dim),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ],
              const SizedBox(height: 22),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (recap.topSongs.length > 1)
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          label('Top songs'),
                          const SizedBox(height: 8),
                          for (var i = 0; i < recap.topSongs.length; i++)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 5),
                              child: Text(
                                '${i + 1}  ${recap.topSongs[i].name}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: style(13.5),
                              ),
                            ),
                        ],
                      ),
                    ),
                  if (recap.topSongs.length > 1 && recap.topArtists.isNotEmpty)
                    const SizedBox(width: 14),
                  if (recap.topArtists.isNotEmpty)
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          label('Top artists'),
                          const SizedBox(height: 8),
                          for (var i = 0; i < recap.topArtists.length; i++)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 5),
                              child: Text(
                                '${i + 1}  ${recap.topArtists[i].name}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: style(
                                  13.5,
                                  weight: i == 0
                                      ? FontWeight.w800
                                      : FontWeight.w600,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 18),
              label('Month by month'),
              const SizedBox(height: 10),
              _MonthBars(recap: recap, color: accent, dim: dim),
              const SizedBox(height: 20),
              Row(
                children: [
                  _CardStat(
                    value: _months[recap.topMonth].substring(0, 3),
                    label: 'Top month',
                    dim: dim,
                  ),
                  _CardStat(
                    value: '${recap.longestStreak}d',
                    label: 'Longest streak',
                    dim: dim,
                  ),
                  _CardStat(
                    value: '${recap.activeDays}',
                    label: 'Days listened',
                    dim: dim,
                  ),
                ],
              ),
              if (topArtist != null) ...[
                const SizedBox(height: 18),
                Text(
                  'Your artist of the year: ${topArtist.name}',
                  style: style(13, weight: FontWeight.w700, color: accent),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _MonthBars extends StatelessWidget {
  const _MonthBars({
    required this.recap,
    required this.color,
    required this.dim,
  });

  final YearRecap recap;
  final Color color;
  final Color dim;

  @override
  Widget build(BuildContext context) {
    final maxMs = recap.monthly.fold<int>(
      0,
      (m, d) => d.inMilliseconds > m ? d.inMilliseconds : m,
    );
    final top = recap.topMonth;
    return Column(
      children: [
        SizedBox(
          height: 56,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              for (var i = 0; i < 12; i++)
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 2.5),
                    child: Container(
                      height: maxMs == 0
                          ? 3
                          : (56 * recap.monthly[i].inMilliseconds / maxMs)
                                .clamp(3, 56)
                                .toDouble(),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(4),
                        color: i == top
                            ? color
                            : Colors.white.withValues(alpha: 0.35),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 5),
        Row(
          children: [
            for (var i = 0; i < 12; i++)
              Expanded(
                child: Center(
                  child: Text(
                    _months[i].substring(0, 1),
                    style: TextStyle(
                      fontSize: 10,
                      color: dim,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }
}

class _CardStat extends StatelessWidget {
  const _CardStat({
    required this.value,
    required this.label,
    required this.dim,
  });

  final String value;
  final String label;
  final Color dim;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            value,
            style: const TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w900,
              color: Colors.white,
            ),
          ),
          Text(label, style: TextStyle(fontSize: 11, color: dim)),
        ],
      ),
    );
  }
}

/// Playable list of the year's top songs under the card.
class _TopSongsList extends ConsumerWidget {
  const _TopSongsList({required this.recap});

  final YearRecap recap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final songsById = ref.watch(songsByIdProvider);
    final songs = [
      for (final item in recap.topSongs)
        if (item.songId != null && songsById[item.songId] != null)
          songsById[item.songId]!,
    ];
    if (songs.isEmpty) return const SizedBox.shrink();
    return GlassPanel(
      blur: false,
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(
        children: [
          ListTile(
            leading: const Icon(Icons.play_circle_fill_rounded, size: 36),
            title: Text('Play your top ${songs.length} of ${recap.year}'),
            onTap: () => ref.read(playbackActionsProvider).playSongs(songs),
          ),
        ],
      ),
    );
  }
}
