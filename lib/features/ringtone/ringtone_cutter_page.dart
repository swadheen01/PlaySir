import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio/just_audio.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../core/audio/audio_providers.dart';
import '../../core/database/models.dart';
import '../../core/platform/native_bridge.dart';
import '../../core/widgets/artwork.dart';
import '../../core/widgets/glass.dart';
import '../../core/widgets/ui_helpers.dart';

const Duration _minClip = Duration(seconds: 1);
const Duration _maxClip = Duration(minutes: 2);
const Duration _fadeLength = Duration(seconds: 2);
const Duration _nudge = Duration(milliseconds: 500);

/// "1:05.3": minutes, seconds and tenths.
String clipTimestamp(Duration d) {
  final ms = math.max(0, d.inMilliseconds);
  final minutes = ms ~/ 60000;
  final seconds = (ms ~/ 1000) % 60;
  final tenths = (ms % 1000) ~/ 100;
  return '$minutes:${seconds.toString().padLeft(2, '0')}.$tenths';
}

/// Length of each fade, at most a third of the clip.
Duration fadeFor(Duration clip) =>
    clip ~/ 3 < _fadeLength ? clip ~/ 3 : _fadeLength;

/// Cut part of a song and save it as a ringtone, notification or alarm.
class RingtoneCutterPage extends ConsumerStatefulWidget {
  const RingtoneCutterPage({super.key, required this.song});

  final Song song;

  @override
  ConsumerState<RingtoneCutterPage> createState() => _RingtoneCutterPageState();
}

enum _DragTarget { start, end, window }

class _RingtoneCutterPageState extends ConsumerState<RingtoneCutterPage> {
  final AudioPlayer _preview = AudioPlayer();
  late final TextEditingController _name = TextEditingController(
    text: widget.song.title,
  );
  StreamSubscription<Duration>? _positionSub;
  StreamSubscription<PlayerState>? _stateSub;

  List<double>? _peaks;
  String? _error;
  Duration _duration = Duration.zero;
  Duration _start = Duration.zero;
  Duration _end = Duration.zero;
  Duration? _playhead; // Absolute position while previewing.
  bool _previewing = false;
  bool _fadeIn = true;
  bool _fadeOut = true;
  bool _saving = false;
  SoundType _type = SoundType.ringtone;

  _DragTarget? _drag;
  double _dragStartX = 0;
  (Duration, Duration) _dragOriginal = (Duration.zero, Duration.zero);

  Duration get _clip => _end - _start;

  @override
  void initState() {
    super.initState();
    _duration = widget.song.duration;
    _setInitialRange();
    _load();
    _stateSub = _preview.playerStateStream.listen((state) {
      if (state.processingState == ProcessingState.completed) _stopPreview();
    });
    _positionSub = _preview.positionStream.listen(_onPreviewPosition);
  }

  void _setInitialRange() {
    _start = Duration.zero;
    _end = _duration < const Duration(seconds: 30)
        ? _duration
        : const Duration(seconds: 30);
  }

  Future<void> _load() async {
    try {
      final results = await (
        NativeBridge.instance.waveform(widget.song.path, buckets: 160),
        _preview.setFilePath(widget.song.path),
      ).wait;
      if (!mounted) return;
      final (peaks, length) = results;
      setState(() {
        _peaks = peaks;
        if (_duration == Duration.zero && length != null) {
          _duration = length;
          _setInitialRange();
        }
      });
    } catch (e) {
      if (mounted) setState(() => _error = "Couldn't read this file");
    }
  }

  @override
  void dispose() {
    _positionSub?.cancel();
    _stateSub?.cancel();
    _preview.dispose();
    _name.dispose();
    super.dispose();
  }

  // ---------------------------------------------------------------------------
  // Preview
  // ---------------------------------------------------------------------------

  void _onPreviewPosition(Duration position) {
    if (!_previewing) return;
    // Imitate the fades so the preview sounds like the saved file.
    final fade = fadeFor(_clip).inMilliseconds;
    var volume = 1.0;
    if (fade > 0) {
      if (_fadeIn && position.inMilliseconds < fade) {
        volume = position.inMilliseconds / fade;
      }
      final left = _clip.inMilliseconds - position.inMilliseconds;
      if (_fadeOut && left < fade) volume = math.min(volume, left / fade);
    }
    _preview.setVolume(volume.clamp(0.0, 1.0));
    setState(() => _playhead = _start + position);
  }

  Future<void> _togglePreview() async {
    if (_previewing) {
      await _stopPreview();
      return;
    }
    await ref.read(audioHandlerProvider).pause();
    try {
      await _preview.setClip(start: _start, end: _end);
      await _preview.seek(Duration.zero);
      await _preview.setVolume(_fadeIn ? 0 : 1);
      setState(() => _previewing = true);
      unawaited(_preview.play());
    } catch (_) {
      if (mounted) showToast(context, "Couldn't play the preview");
    }
  }

  Future<void> _stopPreview() async {
    if (!_previewing) return;
    setState(() {
      _previewing = false;
      _playhead = null;
    });
    await _preview.pause();
  }

  // ---------------------------------------------------------------------------
  // Range editing
  // ---------------------------------------------------------------------------

  /// Sets the range, keeping it between [_minClip] and [_maxClip] long and
  /// inside the song. [moved] says which edge the user is moving.
  void _setRange(
    Duration start,
    Duration end, {
    _DragTarget moved = _DragTarget.window,
  }) {
    final total = _duration;
    if (total <= Duration.zero) return;
    Duration clamp(Duration d) =>
        d < Duration.zero ? Duration.zero : (d > total ? total : d);
    var s = clamp(start), e = clamp(end);
    switch (moved) {
      case _DragTarget.start:
        if (e - s < _minClip) s = e - _minClip;
        if (e - s > _maxClip) s = e - _maxClip;
      case _DragTarget.end:
        if (e - s < _minClip) e = s + _minClip;
        if (e - s > _maxClip) e = s + _maxClip;
      case _DragTarget.window:
        final length = end - start;
        if (s + length > total) s = total - length;
        if (s < Duration.zero) s = Duration.zero;
        e = s + length;
    }
    s = clamp(s);
    e = clamp(e);
    if (s == _start && e == _end) return;
    if (_previewing) unawaited(_stopPreview());
    setState(() {
      _start = s;
      _end = e;
    });
  }

  Duration _atX(double x, double width) => Duration(
    milliseconds: (_duration.inMilliseconds * (x / width).clamp(0.0, 1.0))
        .round(),
  );

  double _xOf(Duration d, double width) => _duration.inMilliseconds == 0
      ? 0
      : width * d.inMilliseconds / _duration.inMilliseconds;

  void _onDragStart(Offset local, double width) {
    final startX = _xOf(_start, width), endX = _xOf(_end, width);
    const grab = 28.0;
    final x = local.dx;
    final toStart = (x - startX).abs(), toEnd = (x - endX).abs();
    if (toStart <= grab || toEnd <= grab) {
      _drag = toStart <= toEnd ? _DragTarget.start : _DragTarget.end;
    } else if (x > startX && x < endX) {
      _drag = _DragTarget.window;
    } else {
      _drag = x < startX ? _DragTarget.start : _DragTarget.end;
    }
    _dragStartX = x;
    _dragOriginal = (_start, _end);
    if (_drag != _DragTarget.window) _onDragUpdate(local, width);
    HapticFeedback.selectionClick();
  }

  void _onDragUpdate(Offset local, double width) {
    final at = _atX(local.dx, width);
    switch (_drag) {
      case _DragTarget.start:
        _setRange(at, _end, moved: _DragTarget.start);
      case _DragTarget.end:
        _setRange(_start, at, moved: _DragTarget.end);
      case _DragTarget.window:
        final delta = _atX(local.dx, width) - _atX(_dragStartX, width);
        _setRange(_dragOriginal.$1 + delta, _dragOriginal.$2 + delta);
      case null:
        break;
    }
  }

  /// Tap: move the nearest edge to the tapped spot.
  void _onTap(Offset local, double width) {
    final at = _atX(local.dx, width);
    final nearStart = (at - _start).abs() <= (at - _end).abs();
    if (nearStart) {
      _setRange(at, _end, moved: _DragTarget.start);
    } else {
      _setRange(_start, at, moved: _DragTarget.end);
    }
  }

  // ---------------------------------------------------------------------------
  // Saving
  // ---------------------------------------------------------------------------

  Future<void> _save({required bool setAsDefault}) async {
    final title = _name.text.trim().isEmpty
        ? widget.song.title
        : _name.text.trim();
    await _stopPreview();
    setState(() => _saving = true);
    final bridge = NativeBridge.instance;
    File? temp;
    try {
      final dir = await getTemporaryDirectory();
      temp = File(
        p.join(
          dir.path,
          'playsir_cut_${DateTime.now().millisecondsSinceEpoch}.wav',
        ),
      );
      final fade = fadeFor(_clip);
      await bridge.cutAudio(
        path: widget.song.path,
        start: _start,
        end: _end,
        outPath: temp.path,
        fadeIn: _fadeIn ? fade : Duration.zero,
        fadeOut: _fadeOut ? fade : Duration.zero,
      );
      final uri = await bridge.saveSound(temp.path, title, _type);
      if (!mounted) return;

      if (!setAsDefault) {
        showToast(
          context,
          'Saved to ${_type.label}s · pick it in your sound settings',
        );
        return;
      }
      var allowed = await bridge.canWriteSettings();
      if (!allowed && mounted) {
        final go = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('Allow changing sounds?'),
            content: Text(
              'To set "$title" as your ${_type.label.toLowerCase()}, Android needs '
              'you to allow PlaySir to "Modify system settings". It is only used for this.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(false),
                child: const Text('Not now'),
              ),
              FilledButton(
                onPressed: () => Navigator.of(context).pop(true),
                child: const Text('Open settings'),
              ),
            ],
          ),
        );
        if (go == true) allowed = await bridge.requestWriteSettings();
      }
      if (!mounted) return;
      if (allowed) {
        await bridge.setDefaultSound(uri, _type);
        if (mounted) {
          showToast(context, 'Set as your ${_type.label.toLowerCase()}');
        }
      } else {
        showToast(
          context,
          'Saved to ${_type.label}s · pick it in your sound settings',
        );
      }
    } catch (e) {
      if (mounted) {
        showToast(
          context,
          "Couldn't save: ${e is PlatformException ? e.message : e}",
        );
      }
    } finally {
      if (temp != null && temp.existsSync()) {
        try {
          temp.deleteSync();
        } on FileSystemException {
          // Temp files are cleared by the system anyway.
        }
      }
      if (mounted) setState(() => _saving = false);
    }
  }

  // ---------------------------------------------------------------------------
  // UI
  // ---------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final song = widget.song;
    final ready = _peaks != null && _duration > Duration.zero;

    return GlassPage(
      appBar: AppBar(
        title: const Text('Ringtone cutter'),
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
      ),
      body: _error != null
          ? GlassMessage(icon: Icons.error_outline_rounded, title: _error!)
          : ListView(
              padding: EdgeInsets.fromLTRB(
                16,
                4,
                16,
                shellBottomPadding(context) + 16,
              ),
              children: [
                Row(
                  children: [
                    Artwork(path: song.artPath, size: 52, radius: 14),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            song.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleMedium,
                          ),
                          Text(
                            song.displayArtist,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                GlassPanel(
                  blur: false,
                  padding: const EdgeInsets.fromLTRB(12, 16, 12, 12),
                  child: Column(
                    children: [
                      SizedBox(
                        height: 150,
                        child: !ready
                            ? const Center(child: CircularProgressIndicator())
                            : LayoutBuilder(
                                builder: (context, constraints) {
                                  final width = constraints.maxWidth;
                                  return GestureDetector(
                                    behavior: HitTestBehavior.opaque,
                                    onTapUp: (d) =>
                                        _onTap(d.localPosition, width),
                                    onHorizontalDragStart: (d) =>
                                        _onDragStart(d.localPosition, width),
                                    onHorizontalDragUpdate: (d) =>
                                        _onDragUpdate(d.localPosition, width),
                                    onHorizontalDragEnd: (_) => _drag = null,
                                    child: CustomPaint(
                                      size: Size(width, 150),
                                      painter: _WaveformPainter(
                                        peaks: _peaks!,
                                        start:
                                            _start.inMilliseconds /
                                            _duration.inMilliseconds,
                                        end:
                                            _end.inMilliseconds /
                                            _duration.inMilliseconds,
                                        playhead: _playhead == null
                                            ? null
                                            : _playhead!.inMilliseconds /
                                                  _duration.inMilliseconds,
                                        active: scheme.primary,
                                        accent: scheme.tertiary,
                                        idle: scheme.onSurface.withValues(
                                          alpha: 0.22,
                                        ),
                                        handle: scheme.onSurface,
                                      ),
                                    ),
                                  );
                                },
                              ),
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          _EdgeControl(
                            label: 'Start',
                            value: _start,
                            onMinus: () => _setRange(
                              _start - _nudge,
                              _end,
                              moved: _DragTarget.start,
                            ),
                            onPlus: () => _setRange(
                              _start + _nudge,
                              _end,
                              moved: _DragTarget.start,
                            ),
                          ),
                          Expanded(
                            child: Column(
                              children: [
                                Text(
                                  clipTimestamp(_clip),
                                  style: theme.textTheme.titleLarge?.copyWith(
                                    fontWeight: FontWeight.w800,
                                    color: scheme.primary,
                                    fontFeatures: const [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                                Text(
                                  'length',
                                  style: theme.textTheme.labelSmall,
                                ),
                              ],
                            ),
                          ),
                          _EdgeControl(
                            label: 'End',
                            value: _end,
                            alignEnd: true,
                            onMinus: () => _setRange(
                              _start,
                              _end - _nudge,
                              moved: _DragTarget.end,
                            ),
                            onPlus: () => _setRange(
                              _start,
                              _end + _nudge,
                              moved: _DragTarget.end,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    FilterChip(
                      label: const Text('Fade in'),
                      selected: _fadeIn,
                      onSelected: (v) => setState(() => _fadeIn = v),
                    ),
                    const SizedBox(width: 8),
                    FilterChip(
                      label: const Text('Fade out'),
                      selected: _fadeOut,
                      onSelected: (v) => setState(() => _fadeOut = v),
                    ),
                    const Spacer(),
                    SizedBox.square(
                      dimension: 56,
                      child: FilledButton(
                        style: FilledButton.styleFrom(
                          shape: const CircleBorder(),
                          padding: EdgeInsets.zero,
                        ),
                        onPressed: ready ? _togglePreview : null,
                        child: Icon(
                          _previewing
                              ? Icons.stop_rounded
                              : Icons.play_arrow_rounded,
                          size: 30,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: _name,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: const InputDecoration(
                    labelText: 'Name',
                    prefixIcon: Icon(Icons.music_note_rounded),
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  child: SegmentedButton<SoundType>(
                    showSelectedIcon: false,
                    segments: [
                      for (final t in SoundType.values)
                        ButtonSegment(value: t, label: Text(t.label)),
                    ],
                    selected: {_type},
                    onSelectionChanged: (s) => setState(() => _type = s.first),
                  ),
                ),
                const SizedBox(height: 20),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size.fromHeight(52),
                        ),
                        onPressed: ready && !_saving
                            ? () => _save(setAsDefault: false)
                            : null,
                        child: const Text('Save only'),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      flex: 2,
                      child: FilledButton.icon(
                        style: FilledButton.styleFrom(
                          minimumSize: const Size.fromHeight(52),
                        ),
                        onPressed: ready && !_saving
                            ? () => _save(setAsDefault: true)
                            : null,
                        icon: _saving
                            ? const SizedBox.square(
                                dimension: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(Icons.notifications_active_rounded),
                        label: Text('Set as ${_type.label.toLowerCase()}'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Text(
                  'Drag the edges or the highlighted part. Clips can be '
                  '${_minClip.inSeconds} s to ${_maxClip.inMinutes} min long and are '
                  'saved to your phone\'s ${_type.label}s folder.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.onSurface.withValues(alpha: 0.6),
                  ),
                ),
              ],
            ),
    );
  }
}

class _EdgeControl extends StatelessWidget {
  const _EdgeControl({
    required this.label,
    required this.value,
    required this.onMinus,
    required this.onPlus,
    this.alignEnd = false,
  });

  final String label;
  final Duration value;
  final VoidCallback onMinus;
  final VoidCallback onPlus;
  final bool alignEnd;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: alignEnd
          ? CrossAxisAlignment.end
          : CrossAxisAlignment.start,
      children: [
        Text(label, style: theme.textTheme.labelSmall),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              visualDensity: VisualDensity.compact,
              tooltip: '$label −0.5 s',
              onPressed: onMinus,
              icon: const Icon(Icons.remove_rounded, size: 18),
            ),
            Text(
              clipTimestamp(value),
              style: theme.textTheme.titleSmall?.copyWith(
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            IconButton(
              visualDensity: VisualDensity.compact,
              tooltip: '$label +0.5 s',
              onPressed: onPlus,
              icon: const Icon(Icons.add_rounded, size: 18),
            ),
          ],
        ),
      ],
    );
  }
}

class _WaveformPainter extends CustomPainter {
  _WaveformPainter({
    required this.peaks,
    required this.start,
    required this.end,
    required this.playhead,
    required this.active,
    required this.accent,
    required this.idle,
    required this.handle,
  });

  final List<double> peaks;
  final double start;
  final double end;
  final double? playhead;
  final Color active;
  final Color accent;
  final Color idle;
  final Color handle;

  @override
  void paint(Canvas canvas, Size size) {
    const handleRadius = 9.0;
    final waveHeight = size.height - handleRadius * 2 - 4;
    final mid = waveHeight / 2;
    final startX = size.width * start, endX = size.width * end;

    // Selected window background.
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTRB(startX, 0, endX, waveHeight),
        const Radius.circular(8),
      ),
      Paint()..color = active.withValues(alpha: 0.12),
    );

    // Bars.
    final count = peaks.isEmpty ? 1 : peaks.length;
    final step = size.width / count;
    final barWidth = math.max(1.0, step * 0.6);
    final selected = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [accent, active, accent],
      ).createShader(Rect.fromLTWH(0, 0, size.width, waveHeight))
      ..strokeCap = StrokeCap.round
      ..strokeWidth = barWidth;
    final other = Paint()
      ..color = idle
      ..strokeCap = StrokeCap.round
      ..strokeWidth = barWidth;
    for (var i = 0; i < peaks.length; i++) {
      final x = step * (i + 0.5);
      final h = math.max(2.0, peaks[i].clamp(0.0, 1.0) * (waveHeight - 8));
      final inside = x >= startX && x <= endX;
      canvas.drawLine(
        Offset(x, mid - h / 2),
        Offset(x, mid + h / 2),
        inside ? selected : other,
      );
    }

    // Playhead.
    final ph = playhead;
    if (ph != null) {
      final x = size.width * ph;
      canvas.drawLine(
        Offset(x, 0),
        Offset(x, waveHeight),
        Paint()
          ..color = accent
          ..strokeWidth = 2,
      );
    }

    // Edge handles: a line with a knob below the waveform.
    final line = Paint()
      ..color = handle
      ..strokeWidth = 2.5;
    final knob = Paint()..color = active;
    final ring = Paint()
      ..color = handle
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    for (final x in [startX, endX]) {
      canvas.drawLine(Offset(x, 0), Offset(x, waveHeight + 4), line);
      final c = Offset(x, size.height - handleRadius - 1);
      canvas.drawCircle(c, handleRadius, knob);
      canvas.drawCircle(c, handleRadius, ring);
    }
  }

  @override
  bool shouldRepaint(_WaveformPainter old) =>
      old.peaks != peaks ||
      old.start != start ||
      old.end != end ||
      old.playhead != playhead ||
      old.active != active ||
      old.idle != idle;
}
