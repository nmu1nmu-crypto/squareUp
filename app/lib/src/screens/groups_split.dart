import 'package:material_ui/material_ui.dart';

import '../layout.dart';
import '../theme.dart';
import 'groups_screen.dart';

/// The Groups tab. On a wide screen (an unfolded iPhone Duo on its side,
/// a tablet) the group list stays on the left and [child], the tab's own
/// pages, fills the right. On a phone only [child] shows.
///
/// The right-hand pane is the same widget in both layouts, so folding or
/// unfolding keeps the open group, its scroll position and any open sheet.
class GroupsSplit extends StatelessWidget {
  const GroupsSplit({super.key, required this.openId, required this.child});

  /// The group open on the right, if any.
  final String? openId;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final wide = Layout.isWide(context);
    return Row(
      children: [
        if (wide) ...[
          SizedBox(
            key: const ValueKey('groups-list-pane'),
            width: Layout.listPaneWidth,
            child: OpenGroup(id: openId, child: const GroupsScreen()),
          ),
          VerticalDivider(
            key: const ValueKey('groups-pane-divider'),
            width: 1,
            thickness: 1,
            color: context.sq.line,
          ),
        ],
        Expanded(
          key: const ValueKey('groups-detail-pane'),
          child: SplitPane(active: wide, child: child),
        ),
      ],
    );
  }
}

/// The first page of the Groups tab: the list on a phone, and a prompt to
/// pick a group on a wide screen, where the list is already on the left.
class GroupsHome extends StatelessWidget {
  const GroupsHome({super.key});

  @override
  Widget build(BuildContext context) {
    if (!SplitPane.of(context)) return const GroupsScreen();
    final text = Theme.of(context).textTheme;
    return Scaffold(
      key: const Key('groups-pick-one'),
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.group_rounded, size: 56, color: context.sq.tabInactive),
            const SizedBox(height: 12),
            Text('Pick a group', style: text.titleLarge),
            const SizedBox(height: 4),
            Text(
              'Its expenses and balances show here.',
              style: text.bodyMedium?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
