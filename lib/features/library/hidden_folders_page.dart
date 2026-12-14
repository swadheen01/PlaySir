import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/database/models.dart';
import '../../core/settings/app_settings.dart';
import '../../core/widgets/glass.dart';
import '../../core/widgets/ui_helpers.dart';
import 'collection_pages.dart';
import 'library_providers.dart';

/// Shortens storage paths: "/storage/emulated/0/Music" -> "Music".
String friendlyFolderPath(String path) {
  const internal = '/storage/emulated/0';
  if (path == internal) return 'Internal storage';
  if (path.startsWith('$internal/')) return path.substring(internal.length + 1);
  final sd = RegExp(r'^/storage/[0-9A-F]{4}-[0-9A-F]{4}').firstMatch(path);
  if (sd != null) {
    final rest = path.substring(sd.end);
    return 'SD card${rest.isEmpty ? '' : ' $rest'}';
  }
  return path;
}

/// Hides [folder] from the library, with an Undo in the snack bar.
void hideFolderWithUndo(BuildContext context, WidgetRef ref, String folder) {
  final controller = ref.read(settingsProvider.notifier);
  controller.hideFolder(folder);
  final messenger = ScaffoldMessenger.maybeOf(context);
  messenger
    ?..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        content: Text('Hid "${friendlyFolderPath(folder)}"'),
        action: SnackBarAction(
          label: 'Undo',
          onPressed: () => controller.showFolder(folder),
        ),
      ),
    );
}

/// Turn folders on or off for the library, e.g. WhatsApp Audio or call
/// recordings. Hiding is instant and needs no rescan.
class HiddenFoldersPage extends ConsumerWidget {
  const HiddenFoldersPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final settings = ref.watch(settingsProvider);
    final controller = ref.read(settingsProvider.notifier);
    final folders = ref.watch(allFolderPathsProvider);
    final songs = ref.watch(allSongsProvider).value ?? const <Song>[];
    final counts = <String, int>{};
    for (final s in songs) {
      counts.update(s.folder, (n) => n + 1, ifAbsent: () => 1);
    }
    final hiddenCount = folders.where(settings.isFolderHidden).length;

    return GlassPage(
      appBar: AppBar(
        title: const Text('Folders in library'),
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
      ),
      body: folders.isEmpty
          ? const GlassMessage(
              icon: Icons.folder_off_rounded,
              title: 'No folders yet',
              message: 'Scan your library first.',
            )
          : ListView.builder(
              padding: EdgeInsets.only(bottom: shellBottomPadding(context)),
              itemCount: folders.length + 1,
              itemBuilder: (context, i) {
                if (i == 0) {
                  return Padding(
                    padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
                    child: Text(
                      hiddenCount == 0
                          ? 'Switch off folders you never want to see, like voice '
                                'notes or call recordings. Their songs stay on the device.'
                          : '$hiddenCount hidden · switch a folder back on to show it again.',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.onSurface.withValues(
                          alpha: 0.7,
                        ),
                      ),
                    ),
                  );
                }
                final folder = folders[i - 1];
                final directlyHidden = settings.hiddenFolders.contains(folder);
                final hidden = settings.isFolderHidden(folder);
                // Hidden because a parent folder is hidden: change the parent instead.
                final inherited = hidden && !directlyHidden;
                return SwitchListTile(
                  secondary: Icon(
                    hidden ? Icons.folder_off_rounded : Icons.folder_rounded,
                    color: hidden
                        ? theme.colorScheme.onSurface.withValues(alpha: 0.4)
                        : theme.colorScheme.primary,
                  ),
                  title: Text(
                    friendlyFolderPath(folder),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: Text(
                    inherited
                        ? 'Hidden with its parent folder'
                        : songCountLabel(counts[folder] ?? 0),
                  ),
                  value: !hidden,
                  onChanged: inherited
                      ? null
                      : (show) => show
                            ? controller.showFolder(folder)
                            : controller.hideFolder(folder),
                );
              },
            ),
    );
  }
}
