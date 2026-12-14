import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/audio/audio_providers.dart';
import '../../core/audio/equalizer_controller.dart';
import '../../core/database/backup_service.dart';
import '../../core/database/database_providers.dart';
import '../../core/platform/native_bridge.dart';
import '../../core/settings/app_settings.dart';
import '../../core/widgets/glass.dart';
import '../../core/widgets/ui_helpers.dart';

BackupService _service(WidgetRef ref) => BackupService(
  ref.read(appDatabaseProvider),
  ref.read(sharedPreferencesProvider),
);

/// Writes a backup file and lets the user save it to Downloads or send it
/// somewhere (Drive, email, another phone).
Future<void> exportBackup(BuildContext context, WidgetRef ref) async {
  final File file;
  try {
    // Include the listening heard since the last write.
    await ref.read(audioHandlerProvider).listeningTracker.flush();
    final json = await _service(ref).exportJson();
    final dir = await getTemporaryDirectory();
    file = File(p.join(dir.path, BackupService.fileName()));
    await file.writeAsString(json, flush: true);
  } catch (e) {
    if (context.mounted) showToast(context, "Couldn't create the backup: $e");
    return;
  }
  if (!context.mounted) return;

  final box = context.findRenderObject() as RenderBox?;
  final origin = box == null ? null : box.localToGlobal(Offset.zero) & box.size;
  await showGlassSheet<void>(
    context,
    builder: (sheetContext) => Padding(
      padding: const EdgeInsets.fromLTRB(8, 4, 8, 12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
            child: Text(
              'Backup ready',
              style: Theme.of(sheetContext).textTheme.titleLarge,
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Text(
              '${p.basename(file.path)} · ${(file.lengthSync() / 1024).toStringAsFixed(0)} KB\n'
              'Playlists, favourites, listening stats, history and settings.',
              style: Theme.of(sheetContext).textTheme.bodyMedium,
            ),
          ),
          if (NativeBridge.instance.isAndroid)
            ListTile(
              leading: const Icon(Icons.download_rounded),
              title: const Text('Save to Downloads'),
              subtitle: const Text('Download/PlaySir on this phone'),
              onTap: () async {
                Navigator.of(sheetContext).pop();
                try {
                  final where = await NativeBridge.instance.saveToDownloads(
                    source: file.path,
                    name: p.basename(file.path),
                  );
                  if (context.mounted) showToast(context, 'Saved to $where');
                } catch (e) {
                  if (context.mounted) showToast(context, "Couldn't save: $e");
                }
              },
            ),
          ListTile(
            leading: const Icon(Icons.ios_share_rounded),
            title: const Text('Share or send'),
            subtitle: const Text('Google Drive, email, another phone…'),
            onTap: () async {
              Navigator.of(sheetContext).pop();
              try {
                await SharePlus.instance.share(
                  ShareParams(
                    files: [XFile(file.path, mimeType: 'application/json')],
                    subject: 'PlaySir backup',
                    sharePositionOrigin: origin,
                  ),
                );
              } catch (_) {
                if (context.mounted) {
                  showToast(context, "Couldn't share the backup");
                }
              }
            },
          ),
        ],
      ),
    ),
  );
}

/// Picks a backup file and merges it into this library.
Future<void> restoreBackup(BuildContext context, WidgetRef ref) async {
  final Map<String, Object?> data;
  try {
    final picked = await FilePicker.pickFile(
      dialogTitle: 'Choose a PlaySir backup',
    );
    if (picked == null) return;
    data = BackupService.parse(
      utf8.decode(await picked.readAsBytes(), allowMalformed: true),
    );
  } on BackupFormatException catch (e) {
    if (context.mounted) showToast(context, e.message);
    return;
  } catch (e) {
    if (context.mounted) showToast(context, "Couldn't open the file: $e");
    return;
  }
  if (!context.mounted) return;

  final created = DateTime.tryParse('${data['createdAt']}');
  final songs = (data['songs'] as List?)?.length ?? 0;
  final playlists = (data['playlists'] as List?)?.length ?? 0;
  final ok = await confirmDialog(
    context,
    title: 'Restore this backup?',
    message:
        '${created == null ? 'Backup' : 'Backup from ${created.day}/${created.month}/${created.year}'}'
        ' with $playlists playlists and stats for $songs songs.\n\n'
        'It is merged with what you have: nothing is deleted, counts keep the '
        'higher value, and your settings are replaced by the backup\'s.',
    confirmLabel: 'Restore',
  );
  if (!ok || !context.mounted) return;

  try {
    await ref.read(audioHandlerProvider).listeningTracker.flush();
    final summary = await _service(ref).restore(data);
    await ref.read(statsRecorderProvider).reloadLifetime();
    ref
      ..invalidate(settingsProvider)
      ..invalidate(equalizerProvider)
      ..invalidate(favoriteIdsProvider);
    ref.read(libraryRevisionProvider.notifier).bump();
    ref.read(statsRevisionProvider.notifier).bump();
    ref.read(playlistsRevisionProvider.notifier).bump();
    if (context.mounted) {
      showToast(
        context,
        'Restored · ${summary.songsMatched} songs matched'
        '${summary.songsMissing > 0 ? ', ${summary.songsMissing} not on this phone' : ''}'
        ' · ${summary.playlists} playlists',
      );
    }
  } catch (e) {
    if (context.mounted) showToast(context, "Restore failed: $e");
  }
}
