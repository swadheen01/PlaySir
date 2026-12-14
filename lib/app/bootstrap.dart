import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app.dart';
import '../features/splash/splash_screen.dart';
import 'startup.dart';

/// Root widget. Shows the animated splash while [startPlaySir] runs, then
/// cross-fades into the app once both the intro and startup are done.
///
/// This only happens when the process starts fresh (first launch, or after the
/// app was closed). Coming back from the background resumes the existing app
/// and never shows the splash again.
class AppBootstrap extends StatefulWidget {
  const AppBootstrap({super.key});

  @override
  State<AppBootstrap> createState() => _AppBootstrapState();
}

class _AppBootstrapState extends State<AppBootstrap> {
  static const _splashKey = ValueKey('splash');
  static const _appKey = ValueKey('app');

  ProviderContainer? _container;
  Object? _error;
  bool _introDone = false;

  @override
  void initState() {
    super.initState();
    startPlaySir().then(
      (container) {
        if (mounted) setState(() => _container = container);
      },
      onError: (Object error, StackTrace stack) {
        FlutterError.reportError(
          FlutterErrorDetails(
            exception: error,
            stack: stack,
            library: 'PlaySir startup',
          ),
        );
        if (mounted) setState(() => _error = error);
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final container = _container;

    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 650),
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeInCubic,
      transitionBuilder: (child, animation) {
        // The splash zooms gently towards the viewer as it fades away, and
        // the app settles in from slightly smaller underneath it.
        final isSplash = child.key == _splashKey;
        return FadeTransition(
          opacity: animation,
          child: ScaleTransition(
            scale: Tween<double>(
              begin: isSplash ? 1.12 : 0.96,
              end: 1,
            ).animate(animation),
            child: child,
          ),
        );
      },
      child: container != null && _introDone
          ? UncontrolledProviderScope(
              key: _appKey,
              container: container,
              child: const PlaySirApp(),
            )
          : SplashScreen(
              key: _splashKey,
              error: _error,
              onFinished: () => setState(() => _introDone = true),
            ),
    );
  }
}
