import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Tabs of the bottom navigation bar.
enum ShellTab { library, playlists, stats }

/// The selected bottom tab, so any page can switch tabs (e.g. the Library
/// menu jumping to Stats).
class ShellTabController extends Notifier<ShellTab> {
  @override
  ShellTab build() => ShellTab.library;

  void select(ShellTab tab) => state = tab;
}

final shellTabProvider = NotifierProvider<ShellTabController, ShellTab>(
  ShellTabController.new,
);

/// Lets pages consume the system back button before the shell does (e.g. to
/// leave multi-select). Handlers return true when they handled it; the most
/// recently added runs first.
abstract final class ShellBackHandlers {
  static final List<bool Function()> _handlers = [];

  static void add(bool Function() handler) => _handlers.add(handler);

  static void remove(bool Function() handler) => _handlers.remove(handler);

  static bool handle() {
    for (final handler in _handlers.reversed.toList()) {
      if (handler()) return true;
    }
    return false;
  }
}
