import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../theme.dart';

/// Bottom tab bar: Home, Groups, (+), Activity, Profile.
class AppShell extends StatelessWidget {
  const AppShell({super.key, required this.shell});
  final StatefulNavigationShell shell;

  /// The Groups tab: index of its branch in the shell.
  static const groupsTab = 1;

  /// Tapping the current tab goes back to its top page. The Groups tab always
  /// opens on the list of groups, not the last group page left open there.
  void _go(int index) => shell.goBranch(
    index,
    initialLocation: index == shell.currentIndex || index == groupsTab,
  );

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
                _Tab('Home', Icons.home_rounded, 0, shell.currentIndex, _go),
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
