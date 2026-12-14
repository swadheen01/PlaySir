import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/database/database_providers.dart';
import '../../core/database/models.dart';
import '../../core/platform/native_bridge.dart';
import '../../core/widgets/ui_helpers.dart';
import 'collection_pages.dart';

/// Deletes the songs' files from the device after confirmation, and removes
/// them from the library. Returns how many were deleted.
Future<int> deleteSongsFromDevice(
  BuildContext context,
  WidgetRef ref,
  List<Song> songs,
) async {
  if (songs.isEmpty) return 0;
  final ok = await confirmDialog(
    context,
    title: songs.length == 1
        ? 'Delete this song?'
        : 'Delete ${songs.length} songs?',
    message: songs.length == 1
        ? '"${songs.first.title}" will be permanently deleted from this device.'
        : 'These ${songCountLabel(songs.length)} will be permanently deleted from this device.',
  );
  if (!ok) return 0;

  final List<String> deleted;
  try {
    deleted = await NativeBridge.instance.deleteFiles([
      for (final s in songs) s.path,
    ]);
  } catch (e) {
    if (context.mounted) showToast(context, "Couldn't delete: $e");
    return 0;
  }
  final gone = deleted.toSet();
  final ids = [
    for (final s in songs)
      if (gone.contains(s.path)) s.id,
  ];
  await ref.read(songRepositoryProvider).deleteSongs(ids);
  ref.read(libraryRevisionProvider.notifier).bump();
  if (context.mounted) {
    showToast(
      context,
      ids.isEmpty
          ? 'Nothing was deleted'
          : ids.length == songs.length
          ? 'Deleted ${songCountLabel(ids.length)}'
          : 'Deleted ${ids.length} of ${songs.length}',
    );
  }
  return ids.length;
}

/// Shares the audio files through the system share sheet.
Future<void> shareSongFiles(BuildContext context, List<Song> songs) async {
  final existing = [
    for (final s in songs)
      if (File(s.path).existsSync()) s,
  ];
  if (existing.isEmpty) {
    showToast(context, 'These files are no longer on the device');
    return;
  }
  final box = context.findRenderObject() as RenderBox?;
  try {
    await SharePlus.instance.share(
      ShareParams(
        files: [for (final s in existing) XFile(s.path)],
        text: existing.length == 1
            ? '${existing.first.title} · ${existing.first.displayArtist}'
            : existing.map((s) => '${s.title} · ${s.displayArtist}').join('\n'),
        subject: existing.length == 1
            ? existing.first.title
            : 'Songs from PlaySir',
        sharePositionOrigin: box == null
            ? null
            : box.localToGlobal(Offset.zero) & box.size,
      ),
    );
  } catch (_) {
    if (context.mounted) showToast(context, "Couldn't share");
  }
}
