import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/widgets/glass.dart';
import '../features/library/library_providers.dart';
import '../features/library/library_screen.dart';
import '../features/player/mini_player.dart';
import '../features/playlists/playlists_screen.dart';
import '../features/stats/stats_screen.dart';
import 'shell_navigation.dart';

/// Three tabs, each with its own navigation stack, under a floating glass
/// mini-player and navigation bar that stay visible on every page.
class AppShell extends ConsumerStatefulWidget {
  const AppShell({super.key});

  @override
  ConsumerState<AppShell> createState() => _AppShellState();
}

class _AppShellState extends ConsumerState<AppShell> {
  int get _index => ref.read(shellTabProvider).index;
  final List<GlobalKey<NavigatorState>> _navigatorKeys = List.generate(
    3,
    (_) => GlobalKey<NavigatorState>(),
  );

  static const List<Widget> _roots = [
    LibraryScreen(),
    PlaylistsScreen(),
    StatsScreen(),
  ];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(scanControllerProvider.notifier).initialize();
    });
  }

  void _select(int index) {
    if (index == _index) {
      // Re-tapping the active tab returns to its root page.
      _navigatorKeys[index].currentState?.popUntil((route) => route.isFirst);
    } else {
      HapticFeedback.selectionClick();
      ref.read(shellTabProvider.notifier).select(ShellTab.values[index]);
    }
  }

  void _handleBack() {
    if (ShellBackHandlers.handle()) return;
    final navigator = _navigatorKeys[_index].currentState;
    if (navigator != null && navigator.canPop()) {
      navigator.pop();
    } else if (_index != 0) {
      ref.read(shellTabProvider.notifier).select(ShellTab.library);
    } else {
      SystemNavigator.pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final index = ref.watch(shellTabProvider).index;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _handleBack();
      },
      child: GlassBackground(
        child: Stack(
          children: [
            Positioned.fill(
              child: IndexedStack(
                index: index,
                children: [
                  for (var i = 0; i < _roots.length; i++)
                    TickerMode(
                      enabled: i == index,
                      // Nested navigators must not share the app's hero controller.
                      child: HeroControllerScope.none(
                        child: Navigator(
                          key: _navigatorKeys[i],
                          onGenerateRoute: (settings) =>
                              MaterialPageRoute<void>(
                                settings: settings,
                                builder: (_) => _roots[i],
                              ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            Positioned(
              left: 12,
              right: 12,
              bottom: 0,
              child: SafeArea(
                top: false,
                minimum: const EdgeInsets.only(bottom: 10),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const MiniPlayer(),
                    _GlassNavBar(index: index, onSelect: _select),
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

class _GlassNavBar extends StatelessWidget {
  const _GlassNavBar({required this.index, required this.onSelect});

  final int index;
  final ValueChanged<int> onSelect;

  static const _items = [
    (Icons.library_music_outlined, Icons.library_music_rounded, 'Library'),
    (Icons.queue_music_outlined, Icons.queue_music_rounded, 'Playlists'),
    (Icons.insights_outlined, Icons.insights_rounded, 'Stats'),
  ];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return GlassPanel(
      radius: 32,
      height: 66,
      strong: true,
      padding: const EdgeInsets.all(6),
      child: Row(
        children: [
          for (var i = 0; i < _items.length; i++)
            Expanded(
              child: Semantics(
                selected: i == index,
                button: true,
                label: _items[i].$3,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => onSelect(i),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 260),
                    curve: Curves.easeOutCubic,
                    margin: const EdgeInsets.symmetric(horizontal: 3),
                    decoration: ShapeDecoration(
                      shape: StadiumBorder(
                        side: BorderSide(
                          color: i == index
                              ? scheme.primary.withValues(alpha: 0.45)
                              : Colors.transparent,
                        ),
                      ),
                      color: i == index
                          ? scheme.primary.withValues(alpha: 0.20)
                          : Colors.transparent,
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          i == index ? _items[i].$2 : _items[i].$1,
                          color: i == index
                              ? scheme.primary
                              : scheme.onSurface.withValues(alpha: 0.7),
                        ),
                        AnimatedSize(
                          duration: const Duration(milliseconds: 260),
                          curve: Curves.easeOutCubic,
                          child: i == index
                              ? Padding(
                                  padding: const EdgeInsets.only(left: 8),
                                  child: Text(
                                    _items[i].$3,
                                    style: theme.textTheme.labelLarge?.copyWith(
                                      color: scheme.primary,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                )
                              : const SizedBox.shrink(),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
