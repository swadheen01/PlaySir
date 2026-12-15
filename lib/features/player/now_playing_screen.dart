import 'dart:io';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/audio/audio_providers.dart';
import '../../core/audio/sleep_timer.dart';
import '../../core/settings/app_settings.dart';
import '../../core/theme/glass_theme.dart';
import '../../core/theme/theme_providers.dart';
import '../../core/utils/duration_format.dart';
import '../../core/widgets/glass.dart';
import '../library/library_providers.dart';
import '../library/widgets/song_actions_sheet.dart';
import '../playlists/add_to_playlist_sheet.dart';
import 'mini_player.dart';
import 'sheets/equalizer_sheet.dart';
import 'sheets/queue_sheet.dart';
import 'sheets/sleep_timer_sheet.dart';
import 'sheets/speed_sheet.dart';
import 'widgets/album_art.dart';
import 'widgets/audio_visualizer.dart';
import 'widgets/circular_seek_art.dart';
import 'widgets/player_controls.dart';

/// Full-screen player. Drag down to dismiss.
class NowPlayingScreen extends ConsumerStatefulWidget {
  const NowPlayingScreen({super.key});

  @override
  ConsumerState<NowPlayingScreen> createState() => _NowPlayingScreenState();
}

class _NowPlayingScreenState extends ConsumerState<NowPlayingScreen> {
  double _dragOffset = 0;
  bool _dragging = false;

  void _onDragUpdate(DragUpdateDetails d) {
    setState(() {
      _dragging = true;
      _dragOffset = max(0, _dragOffset + d.delta.dy);
    });
  }

  void _onDragEnd(DragEndDetails d) {
    final shouldClose = _dragOffset > 140 || (d.primaryVelocity ?? 0) > 800;
    if (shouldClose) {
      Navigator.of(context).maybePop();
    } else {
      setState(() {
        _dragging = false;
        _dragOffset = 0;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final item = ref.watch(currentMediaItemProvider).value;
    final artPath = ref.watch(currentArtPathProvider);
    final artStyle = ref.watch(settingsProvider.select((s) => s.artStyle));
    final showVisualizer = ref.watch(
      settingsProvider.select((s) => s.visualizer),
    );
    final theme = Theme.of(context);

    return Material(
      type: MaterialType.transparency,
      child: AnimatedContainer(
        duration: _dragging ? Duration.zero : const Duration(milliseconds: 220),
        curve: Curves.easeOut,
        transform: Matrix4.translationValues(0, _dragOffset, 0),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(_dragOffset > 0 ? 32 : 0),
          child: Stack(
            fit: StackFit.expand,
            children: [
              _NowPlayingBackground(artPath: artPath),
              SafeArea(
                child: GestureDetector(
                  behavior: HitTestBehavior.translucent,
                  onVerticalDragUpdate: _onDragUpdate,
                  onVerticalDragEnd: _onDragEnd,
                  child: item == null
                      ? _EmptyPlayer(
                          onClose: () => Navigator.of(context).maybePop(),
                        )
                      : LayoutBuilder(
                          builder: (context, constraints) {
                            final disc = artStyle == ArtStyle.disc;
                            final available =
                                constraints.maxHeight -
                                (showVisualizer ? 52 : 0);
                            final artSize = min(
                              constraints.maxWidth - (disc ? 32 : 64),
                              available * (disc ? 0.44 : 0.40),
                            );
                            return Padding(
                              padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
                              child: Column(
                                children: [
                                  _TopBar(album: item.album),
                                  const Spacer(),
                                  Hero(
                                    tag: nowPlayingArtHeroTag,
                                    child: disc
                                        ? CircularSeekArt(
                                            artPath: artPath,
                                            size: artSize,
                                          )
                                        : FramedSquareArt(
                                            artPath: artPath,
                                            size: artSize,
                                          ),
                                  ),
                                  const Spacer(),
                                  Row(
                                    children: [
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              item.title,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: theme
                                                  .textTheme
                                                  .headlineSmall
                                                  ?.copyWith(
                                                    fontWeight: FontWeight.w700,
                                                  ),
                                            ),
                                            const SizedBox(height: 2),
                                            Text(
                                              item.artist ?? '',
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: theme.textTheme.titleSmall
                                                  ?.copyWith(
                                                    color: theme
                                                        .colorScheme
                                                        .onSurface
                                                        .withValues(alpha: 0.7),
                                                  ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      const CurrentFavoriteButton(size: 30),
                                    ],
                                  ),
                                  if (showVisualizer) ...[
                                    const SizedBox(height: 8),
                                    const AudioVisualizer(height: 44),
                                  ],
                                  const SizedBox(height: 16),
                                  GlassPanel(
                                    radius: 32,
                                    padding: const EdgeInsets.fromLTRB(
                                      8,
                                      14,
                                      8,
                                      14,
                                    ),
                                    child: Column(
                                      children: [
                                        SeekBar(showSlider: !disc),
                                        const SizedBox(height: 10),
                                        const TransportControls(),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(height: 12),
                                  const _ActionBar(),
                                ],
                              ),
                            );
                          },
                        ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _NowPlayingBackground extends StatelessWidget {
  const _NowPlayingBackground({required this.artPath});

  final String? artPath;

  @override
  Widget build(BuildContext context) {
    final glass = GlassTheme.of(context);
    final isAmoled = glass.background == Colors.black;
    return RepaintBoundary(
      child: GlassBackground(
        child: artPath == null
            ? const SizedBox.expand()
            : Stack(
                fit: StackFit.expand,
                children: [
                  _BlurredCover(path: artPath!, opacity: isAmoled ? 0.35 : 0.9),
                  DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          glass.background.withValues(alpha: 0.35),
                          glass.background.withValues(alpha: 0.6),
                          glass.background.withValues(alpha: 0.92),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}

/// The cover, heavily blurred, as a backdrop.
///
/// The blur is drawn once per song into a tiny image that is then stretched
/// to fill the screen. A live full-screen blur filter would be recomputed on
/// every frame while the visualizer and progress animate.
class _BlurredCover extends StatefulWidget {
  const _BlurredCover({required this.path, required this.opacity});

  final String path;
  final double opacity;

  @override
  State<_BlurredCover> createState() => _BlurredCoverState();
}

class _BlurredCoverState extends State<_BlurredCover> {
  static const int _size = 48;

  ui.Image? _image;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    _render();
  }

  @override
  void didUpdateWidget(_BlurredCover old) {
    super.didUpdateWidget(old);
    if (old.path != widget.path) _render();
  }

  Future<void> _render() async {
    final generation = ++_generation;
    try {
      final bytes = await File(widget.path).readAsBytes();
      final codec = await ui.instantiateImageCodec(
        bytes,
        targetWidth: _size,
        targetHeight: _size,
      );
      final source = (await codec.getNextFrame()).image;
      codec.dispose();
      final recorder = ui.PictureRecorder();
      Canvas(recorder).drawImageRect(
        source,
        Rect.fromLTWH(0, 0, source.width.toDouble(), source.height.toDouble()),
        const Rect.fromLTWH(0, 0, _size * 1.0, _size * 1.0),
        Paint()
          ..filterQuality = FilterQuality.medium
          ..imageFilter = ui.ImageFilter.blur(
            sigmaX: 4,
            sigmaY: 4,
            tileMode: TileMode.mirror,
          ),
      );
      final picture = recorder.endRecording();
      final blurred = await picture.toImage(_size, _size);
      picture.dispose();
      source.dispose();
      if (!mounted || generation != _generation) {
        blurred.dispose();
        return;
      }
      final previous = _image;
      setState(() => _image = blurred);
      previous?.dispose();
    } catch (_) {
      // Unreadable art: keep the plain glass background.
    }
  }

  @override
  void dispose() {
    _image?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final image = _image;
    if (image == null) return const SizedBox.expand();
    return RawImage(
      image: image,
      fit: BoxFit.cover,
      filterQuality: FilterQuality.medium,
      opacity: AlwaysStoppedAnimation(widget.opacity),
    );
  }
}

class _TopBar extends ConsumerWidget {
  const _TopBar({required this.album});

  final String? album;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final song = ref.watch(currentSongProvider);
    return Row(
      children: [
        GlassIconButton(
          icon: Icons.keyboard_arrow_down_rounded,
          iconSize: 28,
          tooltip: 'Close',
          onPressed: () => Navigator.of(context).maybePop(),
        ),
        Expanded(
          child: Column(
            children: [
              Text(
                'NOW PLAYING',
                style: theme.textTheme.labelSmall?.copyWith(
                  letterSpacing: 2,
                  color: theme.colorScheme.onSurface.withValues(alpha: 0.6),
                ),
              ),
              const SizedBox(height: 2),
              Text(
                album ?? '',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleSmall,
              ),
            ],
          ),
        ),
        GlassIconButton(
          icon: Icons.more_horiz_rounded,
          tooltip: 'More',
          onPressed: song == null
              ? null
              : () => showSongActions(context, ref, song),
        ),
      ],
    );
  }
}

/// Queue · Sleep timer · Equalizer · Speed · Add to playlist.
class _ActionBar extends ConsumerWidget {
  const _ActionBar();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final sleep =
        ref.watch(sleepTimerProvider).value ?? SleepTimerState.inactive;
    final speed = ref.watch(playbackSpeedProvider).value ?? 1.0;
    final song = ref.watch(currentSongProvider);

    Widget action({
      required String tooltip,
      required VoidCallback? onTap,
      required Widget child,
    }) => Expanded(
      child: Tooltip(
        message: tooltip,
        child: InkWell(
          borderRadius: BorderRadius.circular(24),
          onTap: onTap,
          child: SizedBox(height: 56, child: Center(child: child)),
        ),
      ),
    );

    return GlassPanel(
      radius: 30,
      height: 58,
      child: Row(
        children: [
          action(
            tooltip: 'Queue',
            onTap: () => showQueueSheet(context),
            child: const Icon(Icons.queue_music_rounded),
          ),
          action(
            tooltip: 'Sleep timer',
            onTap: () => showSleepTimerSheet(context),
            child: sleep.isActive
                ? Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.bedtime_rounded,
                        color: scheme.primary,
                        size: 20,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        sleep.mode == SleepTimerMode.endOfTrack
                            ? 'Track'
                            : sleep.remaining?.toCountdown() ?? '',
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: scheme.primary,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  )
                : const Icon(Icons.bedtime_outlined),
          ),
          action(
            tooltip: 'Equalizer',
            onTap: () => showEqualizerSheet(context),
            child: const Icon(Icons.graphic_eq_rounded),
          ),
          action(
            tooltip: 'Playback speed',
            onTap: () => showSpeedSheet(context),
            child: Text(
              speedLabel(speed),
              style: theme.textTheme.labelLarge?.copyWith(
                fontWeight: FontWeight.w800,
                color: (speed - 1).abs() > 0.01 ? scheme.primary : null,
              ),
            ),
          ),
          action(
            tooltip: 'Add to playlist',
            onTap: song == null
                ? null
                : () => showAddToPlaylistSheet(context, ref, [song]),
            child: const Icon(Icons.playlist_add_rounded),
          ),
        ],
      ),
    );
  }
}

class _EmptyPlayer extends StatelessWidget {
  const _EmptyPlayer({required this.onClose});

  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    return GlassMessage(
      icon: Icons.music_note_rounded,
      title: 'Nothing playing',
      message: 'Pick a song from your library to start listening.',
      action: GlassButton(label: 'Close', onPressed: onClose, primary: true),
    );
  }
}
