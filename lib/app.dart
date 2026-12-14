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
      // Smoothly re-tints the whole UI when the album-art colour changes.
      themeAnimationDuration: const Duration(milliseconds: 600),
      themeAnimationCurve: Curves.easeOut,
      home: const AppShell(),
    );
  }
}
