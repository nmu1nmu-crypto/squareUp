import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../layout.dart';
import '../theme.dart';
import 'no_signal_bar.dart';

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
    final wide = Layout.isWide(context);
    // The shell keeps its place in the tree in both layouts, so folding or
    // unfolding an iPhone Duo keeps every tab's pages and scroll position.
    return Scaffold(
      body: Column(
        children: [
          Expanded(
            child: Row(
              children: [
                if (wide)
                  _SideBar(
                    key: const ValueKey('side-bar'),
                    current: shell.currentIndex,
                    onTab: _go,
                    onAdd: () => context.push(_addLocation(context)),
                  ),
                Expanded(key: const ValueKey('shell'), child: shell),
              ],
            ),
          ),
          const NoSignalBar(),
        ],
      ),
      bottomNavigationBar: wide
          ? null
          : DecoratedBox(
              decoration: BoxDecoration(
                color: context.sq.card,
                border: Border(top: BorderSide(color: context.sq.line)),
              ),
              child: SafeArea(
                top: false,
                child: SizedBox(
                  height: Layout.fit(context, 68, 62),
                  child: Row(
                    children: [
                      for (final t in _tabs.take(2))
                        _Tab(t, shell.currentIndex, _go),
                      Expanded(
                        child: Center(
                          child: _AddButton(
                            onTap: () => context.push(_addLocation(context)),
                          ),
                        ),
                      ),
                      for (final t in _tabs.skip(2))
                        _Tab(t, shell.currentIndex, _go),
                    ],
                  ),
                ),
              ),
            ),
    );
  }
}

typedef _TabInfo = ({String label, IconData icon, int index});

const _tabs = <_TabInfo>[
  (label: 'Home', icon: Icons.home_rounded, index: AppShell.homeTab),
  (label: 'Groups', icon: Icons.group_rounded, index: AppShell.groupsTab),
  (label: 'Activity', icon: Icons.pie_chart_rounded, index: 2),
  (label: 'Profile', icon: Icons.person_rounded, index: 3),
];

/// The green + that adds an expense.
class _AddButton extends StatelessWidget {
  const _AddButton({required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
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
          onTap: onTap,
          child: SizedBox.square(
            dimension: Layout.fit(context, 56, 52),
            child: const Icon(Icons.add_rounded, color: Colors.white, size: 32),
          ),
        ),
      ),
    );
  }
}

/// The tab bar on the left, for wide screens such as an unfolded iPhone Duo
/// on its side: + at the top, then the four tabs.
class _SideBar extends StatelessWidget {
  const _SideBar({
    super.key,
    required this.current,
    required this.onTab,
    required this.onAdd,
  });

  final int current;
  final ValueChanged<int> onTab;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: context.sq.card,
        border: Border(right: BorderSide(color: context.sq.line)),
      ),
      child: SafeArea(
        right: false,
        child: SizedBox(
          width: 88,
          child: Column(
            children: [
              const SizedBox(height: 16),
              _AddButton(onTap: onAdd),
              const SizedBox(height: 20),
              for (final t in _tabs)
                SizedBox(
                  height: 72,
                  child: _Tab(t, current, onTab, expand: false),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Tab extends StatelessWidget {
  const _Tab(this.tab, this.current, this.onTap, {this.expand = true});
  final _TabInfo tab;

  /// In the bottom bar each tab takes an equal share of the width.
  final bool expand;
  final int current;
  final ValueChanged<int> onTap;

  @override
  Widget build(BuildContext context) {
    final active = tab.index == current;
    final color = active ? context.sq.green : context.sq.tabInactive;
    final item = InkWell(
      onTap: () => onTap(tab.index),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(tab.icon, color: color, size: 26),
          const SizedBox(height: 3),
          Text(
            tab.label,
            // One line, so large text never outgrows the bar.
            maxLines: 1,
            softWrap: false,
            overflow: TextOverflow.visible,
            style: TextStyle(
              color: color,
              fontSize: 12,
              fontWeight: active ? FontWeight.w700 : FontWeight.w500,
            ),
          ),
        ],
      ),
    );
    return expand ? Expanded(child: item) : item;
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
