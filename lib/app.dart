import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app/app_shell.dart';
import 'core/theme/theme_providers.dart';

class PlaySirApp extends ConsumerWidget {
  const PlaySirApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final themes = ref.watch(themesProvider);
    return MaterialApp(
      title: 'PlaySir',
      debugShowCheckedModeBanner: false,
      theme: themes.light,
      darkTheme: themes.dark,
      themeMode: themes.mode,
      // Re-tint at once when the album-art colour changes: animating the
      // theme rebuilds the entire app on every frame, which made taps right
      // after a song change feel sluggish.
      themeAnimationDuration: Duration.zero,
      home: const AppShell(),
    );
  }
}
