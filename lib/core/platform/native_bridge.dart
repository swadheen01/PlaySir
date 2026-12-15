import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';

/// Where a cut clip should go.
enum SoundType {
  ringtone('Ringtone'),
  notification('Notification sound'),
  alarm('Alarm sound');

  const SoundType(this.label);
  final String label;
}

/// Calls into PlaySir's Android code (see PlaySirNativePlugin.kt).
///
/// Everything degrades gracefully on iOS, where these features either work
/// with plain file access or are not offered.
class NativeBridge {
  NativeBridge._();

  static final NativeBridge instance = NativeBridge._();

  static const MethodChannel _channel = MethodChannel('playsir/native');
  static const EventChannel _visualizer = EventChannel('playsir/visualizer');

  bool get isAndroid => Platform.isAndroid;

  /// Receives home-screen widget button presses ("playPause", "next",
  /// "previous") while the app is running.
  void setWidgetActionHandler(Future<void> Function(String action) handler) {
    if (!isAndroid) return;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'widgetAction') {
        await handler(call.arguments as String);
      }
      return null;
    });
  }

  // ---------------------------------------------------------------------------
  // Files
  // ---------------------------------------------------------------------------

  /// Deletes [paths]. Android 11+ shows one system confirmation for files
  /// owned by other apps. Returns the paths that are gone afterwards.
  Future<List<String>> deleteFiles(List<String> paths) async {
    if (paths.isEmpty) return const [];
    if (!isAndroid) {
      final deleted = <String>[];
      for (final p in paths) {
        try {
          await File(p).delete();
          deleted.add(p);
        } catch (_) {}
      }
      return deleted;
    }
    final result = await _channel.invokeListMethod<String>('deleteFiles', {
      'paths': paths,
    });
    return result ?? const [];
  }

  /// Replaces [target] with the bytes of [source]. Android 11+ asks the user
  /// once when the file belongs to another app. Returns false if not allowed.
  Future<bool> writeFile({
    required String target,
    required String source,
  }) async {
    if (!isAndroid) {
      await File(source).copy(target);
      return true;
    }
    return await _channel.invokeMethod<bool>('writeFile', {
          'target': target,
          'source': source,
        }) ??
        false;
  }

  /// Saves [source] as Downloads/PlaySir/[name]; returns the shown location.
  Future<String> saveToDownloads({
    required String source,
    required String name,
    String mime = 'application/json',
  }) async {
    final location = await _channel.invokeMethod<String>('saveToDownloads', {
      'source': source,
      'name': name,
      'mime': mime,
    });
    return location ?? name;
  }

  /// Sends the app to the background (like Home) instead of closing it.
  /// Returns false when that isn't possible here.
  Future<bool> moveToBack() async {
    if (!isAndroid) return false;
    try {
      return await _channel.invokeMethod<bool>('moveToBack') ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  // ---------------------------------------------------------------------------
  // Ringtone cutter
  // ---------------------------------------------------------------------------

  /// Peak levels (0..1) of [buckets] slices of the song, for the waveform.
  Future<List<double>> waveform(String path, {int buckets = 120}) async {
    final result = await _channel.invokeListMethod<double>('waveform', {
      'path': path,
      'buckets': buckets,
    });
    return result ?? const [];
  }

  /// Writes [start]..[end] of [path] to [outPath] as WAV with optional fades.
  Future<String> cutAudio({
    required String path,
    required Duration start,
    required Duration end,
    required String outPath,
    Duration fadeIn = Duration.zero,
    Duration fadeOut = Duration.zero,
  }) async {
    final result = await _channel.invokeMethod<String>('cutAudio', {
      'path': path,
      'startMs': start.inMilliseconds,
      'endMs': end.inMilliseconds,
      'fadeInMs': fadeIn.inMilliseconds,
      'fadeOutMs': fadeOut.inMilliseconds,
      'outPath': outPath,
    });
    return result!;
  }

  /// Copies a cut clip into the phone's Ringtones / Notifications / Alarms
  /// folder, so it is listed in the system sound pickers. Returns its URI.
  Future<String> saveSound(String path, String title, SoundType type) async {
    final uri = await _channel.invokeMethod<String>('saveRingtone', {
      'path': path,
      'title': title,
      'type': type.name,
    });
    return uri!;
  }

  Future<bool> canWriteSettings() async =>
      await _channel.invokeMethod<bool>('canWriteSettings') ?? false;

  /// Opens the "Modify system settings" screen; true once allowed.
  Future<bool> requestWriteSettings() async =>
      await _channel.invokeMethod<bool>('requestWriteSettings') ?? false;

  Future<void> setDefaultSound(String uri, SoundType type) =>
      _channel.invokeMethod('setDefaultSound', {'uri': uri, 'type': type.name});

  // ---------------------------------------------------------------------------
  // Visualizer
  // ---------------------------------------------------------------------------

  Stream<List<double>> get visualizerStream => _visualizer
      .receiveBroadcastStream()
      .map((event) => (event as List).cast<double>());

  /// Attaches the visualizer to the player's audio session.
  Future<bool> startVisualizer(int sessionId) async =>
      await _channel.invokeMethod<bool>('startVisualizer', {
        'sessionId': sessionId,
      }) ??
      false;

  Future<void> stopVisualizer() => _channel.invokeMethod('stopVisualizer');

  // ---------------------------------------------------------------------------
  // Home-screen widget
  // ---------------------------------------------------------------------------

  Future<void> updateWidget({
    String? title,
    String? artist,
    String? artPath,
    required bool playing,
  }) async {
    if (!isAndroid) return;
    try {
      await _channel.invokeMethod('updateWidget', {
        'title': title,
        'artist': artist,
        'artPath': artPath,
        'playing': playing,
      });
    } on MissingPluginException {
      // Engine started without the activity (e.g. by a media button); the
      // widget catches up the next time the app is opened.
    }
  }
}
