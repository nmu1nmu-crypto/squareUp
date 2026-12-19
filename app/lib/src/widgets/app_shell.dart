import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../theme.dart';

/// Bottom tab bar: Home, Groups, (+), Activity, Profile.
class AppShell extends StatelessWidget {
  const AppShell({super.key, required this.shell});
  final StatefulNavigationShell shell;

  /// The Groups tab: index of its branch in the shell.
  static const groupsTab = 1;

  /// The Home tab: index of its branch in the shell.
  static const homeTab = 0;

  /// Fires each time Home is tapped in the tab bar, so the Home page can
  /// scroll back up. The value says whether Home was already showing (then
  /// the page glides up; otherwise it is simply put back at the top).
  static final homeTapped = HomeTapSignal();

  /// Tapping the current tab goes back to its top page. The Home and Groups
  /// tabs always open on their first page, not the last page left open there,
  /// and Home also scrolls back to the top.
  void _go(int index) {
    final wasCurrent = index == shell.currentIndex;
    shell.goBranch(
      index,
      initialLocation: wasCurrent || index == homeTab || index == groupsTab,
    );
    if (index == homeTab) homeTapped.fire(animate: wasCurrent);
  }

  /// On a group page the + adds to that group; elsewhere to the newest one.
  static String _addLocation(BuildContext context) {
    final path = GoRouter.of(context)
        .routerDelegate
        .currentConfiguration
        .uri
        .pathSegments;
    if (path.length >= 2 && path[0] == 'groups') {
      return '/add?group=${Uri.encodeQueryComponent(path[1])}';
    }
    return '/add';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: shell,
      bottomNavigationBar: DecoratedBox(
        decoration: BoxDecoration(
          color: context.sq.card,
          border: Border(top: BorderSide(color: context.sq.line)),
        ),
        child: SafeArea(
          top: false,
          child: SizedBox(
            height: 68,
            child: Row(
              children: [
                _Tab(
                  'Home',
                  Icons.home_rounded,
                  homeTab,
                  shell.currentIndex,
                  _go,
                ),
                _Tab(
                  'Groups',
                  Icons.group_rounded,
                  groupsTab,
                  shell.currentIndex,
                  _go,
                ),
                Expanded(
                  child: Center(
                    child: Semantics(
                      button: true,
                      label: 'Add expense',
                      child: Material(
                        color: context.sq.green,
                        shape: const CircleBorder(),
                        elevation: 6,
                        shadowColor: context.sq.green.withValues(alpha: 0.5),
                        child: InkWell(
                          key: const Key('nav-add'),
                          customBorder: const CircleBorder(),
                          onTap: () => context.push(_addLocation(context)),
                          child: const SizedBox(
                            width: 56,
                            height: 56,
                            child: Icon(
                              Icons.add_rounded,
                              color: Colors.white,
                              size: 32,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                _Tab(
                  'Activity',
                  Icons.pie_chart_rounded,
                  2,
                  shell.currentIndex,
                  _go,
                ),
                _Tab(
                  'Profile',
                  Icons.person_rounded,
                  3,
                  shell.currentIndex,
                  _go,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Tab extends StatelessWidget {
  const _Tab(this.label, this.icon, this.index, this.current, this.onTap);
  final String label;
  final IconData icon;
  final int index;
  final int current;
  final ValueChanged<int> onTap;

  @override
  Widget build(BuildContext context) {
    final active = index == current;
    final color = active ? context.sq.green : context.sq.tabInactive;
    return Expanded(
      child: InkWell(
        onTap: () => onTap(index),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, color: color, size: 26),
            const SizedBox(height: 3),
            Text(
              label,
              style: TextStyle(
                color: color,
                fontSize: 12,
                fontWeight: active ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A tap on the Home tab. Listeners read [animate] to choose between
/// gliding up and jumping straight to the top.
class HomeTapSignal extends ChangeNotifier {
  bool animate = false;

  void fire({required bool animate}) {
    this.animate = animate;
    notifyListeners();
  }
}
