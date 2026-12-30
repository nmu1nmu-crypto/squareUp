import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:squared_core/squared_core.dart';

import '../app_scope.dart';
import '../data/models.dart';
import '../data/repository.dart';
import '../data/settle_view.dart';
import '../layout.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'home_screen.dart'
    show GroupCard, GroupSwipe, liftedCard, moveGroup, pinHintFor;

enum GroupFilter {
  all('All groups'),
  outstanding('Groups with balances'),
  owed('Groups that owe you'),
  owe('Groups you owe'),
  archived('Archived groups');

  const GroupFilter(this.label);
  final String label;
}

class GroupsScreen extends StatefulWidget {
  const GroupsScreen({super.key});

  @override
  State<GroupsScreen> createState() => _GroupsScreenState();
}

class _GroupsScreenState extends State<GroupsScreen> {
  GroupFilter _filter = GroupFilter.all;

  /// Groups swiped away, with whether they were archived at the time. Keeps
  /// the row out of the list until the reload shows the new state, as a
  /// swipe needs the row gone straight away.
  final _swiped = <String, bool>{};

  Future<(List<GroupDetail>, SettleView)> _load(SquaredRepository repo) async {
    final groups = repo.loadAllGroups();
    final view = repo.loadSettleView();
    await repo.pinnedGroups();
    return (await groups, await view);
  }

  /// Already loaded by Home, so the tab opens without a spinner.
  (List<GroupDetail>, SettleView)? _ready(SquaredRepository repo) {
    final groups = repo.loadedAllGroups;
    final view = repo.loadedSettleView;
    return groups == null || view == null || repo.loadedPinnedGroups == null
        ? null
        : (groups, view);
  }

  @override
  Widget build(BuildContext context) {
    final repo = AppScope.of(context).repository;
    final text = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Groups'),
        centerTitle: false,
        titleTextStyle: text.headlineMedium,
        toolbarHeight: Layout.fit(context, 68, 56),
        actions: [
          IconButton(
            tooltip: 'Search expenses',
            icon: const Icon(Icons.search_rounded),
            onPressed: () => context.push('/search'),
          ),
          Padding(
            padding: const EdgeInsets.only(right: 16, left: 4),
            child: FilledButton.tonalIcon(
              key: const Key('new-group'),
              style: FilledButton.styleFrom(
                minimumSize: const Size(0, 40),
                backgroundColor: context.sq.mint,
                foregroundColor: context.sq.greenDark,
              ),
              onPressed: () => context.push('/new-group'),
              icon: const Icon(Icons.add_rounded, size: 20),
              label: const Text('Create group'),
            ),
          ),
        ],
      ),
      body: ListenableBuilder(
        listenable: repo,
        builder: (context, _) => FutureBuilder<(List<GroupDetail>, SettleView)>(
          future: _load(repo),
          initialData: _ready(repo),
          builder: (context, snap) {
            if (!snap.hasData) return LoadingOrError(snap);
            final (groups, view) = snap.data!;
            return _body(context, groups, view);
          },
        ),
      ),
    );
  }

  Widget _body(
    BuildContext context,
    List<GroupDetail> groups,
    SettleView view,
  ) {
    final text = Theme.of(context).textTheme;
    final side = Layout.fit(context, 20, 16);
    final overall = OverallBalance.from([
      for (final g in groups) g.summary,
    ], view);
    final net = overall.isEmpty ? Money.zero(view.currency) : overall.first.net;
    final pending = PendingPayment.mine(groups, view);

    bool keep(GroupDetail g) {
      final hidden = g.summary.hidden;
      final was = _swiped[g.summary.id];
      if (was != null) {
        if (was == hidden) return false; // Reload not in yet.
        _swiped.remove(g.summary.id);
      }
      if (_filter == GroupFilter.archived) return hidden;
      if (hidden) return false;
      final total = view.myTotal(g.summary);
      final balances = total != null ? [total] : g.summary.myBalances;
      return switch (_filter) {
        GroupFilter.archived || GroupFilter.all => true,
        GroupFilter.outstanding => balances.any((m) => !m.isZero),
        GroupFilter.owed => balances.any((m) => m.isPositive),
        GroupFilter.owe => balances.any((m) => m.isNegative),
      };
    }

    final pinned =
        AppScope.of(context).repository.loadedPinnedGroups ?? const [];
    // Same order as Home: pinned first, then latest activity.
    final shown = orderGroups(groups.where(keep).toList(), pinned);
    final archivedView = _filter == GroupFilter.archived;
    final pinHint = archivedView
        ? null
        : pinHintFor(
            context,
            shown,
            groups.where((g) => !g.summary.hidden).length,
          );

    Widget card(GroupDetail g) => _swipe(
      context,
      g,
      pinned.contains(g.summary.id),
      GroupCard(
        group: g.summary,
        view: view,
        settled: g.isSettled,
        archiveHint: g.isSettled && !g.summary.hidden,
        pinHint: g.summary.id == pinHint,
        pinned: !archivedView && pinned.contains(g.summary.id),
        // I'm square but others still owe: show what's outstanding.
        details: g.summary.iAmSquare
            ? PendingPayment.inGroup(g, view)
            : [
                for (final p in pending)
                  if (p.group.summary.id == g.summary.id) p,
              ],
      ),
    );

    return CustomScrollView(
      slivers: [
        SliverPadding(
          padding: EdgeInsets.fromLTRB(side, 4, side, 0),
          sliver: SliverList.list(
            children: [
              // Overall balance with the filter menu.
              SoftCard(
                padding: const EdgeInsets.fromLTRB(16, 10, 6, 10),
                child: Row(
                  children: [
                    Expanded(
                      child: Text.rich(
                        key: const Key('overall'),
                        TextSpan(
                          style: text.titleMedium,
                          children: net.isZero
                              ? const [
                                  TextSpan(
                                    text: "Overall, you're all squared up",
                                  ),
                                ]
                              : [
                                  TextSpan(
                                    text: net.isPositive
                                        ? 'Overall, you are owed '
                                        : 'Overall, you owe ',
                                  ),
                                  TextSpan(
                                    text: net.abs().format(),
                                    style: TextStyle(
                                      fontWeight: FontWeight.w700,
                                      color: net.isPositive
                                          ? context.sq.greenDark
                                          : context.sq.owe,
                                    ),
                                  ),
                                ],
                        ),
                      ),
                    ),
                    PopupMenuButton<GroupFilter>(
                      key: const Key('group-filter'),
                      tooltip: 'Filter groups',
                      icon: Icon(
                        Icons.tune_rounded,
                        color: _filter == GroupFilter.all
                            ? context.sq.mutedInk
                            : context.sq.green,
                      ),
                      initialValue: _filter,
                      onSelected: (f) => setState(() => _filter = f),
                      itemBuilder: (_) => [
                        for (final f in GroupFilter.values)
                          CheckedPopupMenuItem(
                            value: f,
                            checked: f == _filter,
                            child: Text(f.label),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              if (_filter != GroupFilter.all)
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 12, 0, 0),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Showing ${_filter.label.toLowerCase()}',
                          style: text.bodyMedium?.copyWith(
                            color: context.sq.mutedInk,
                          ),
                        ),
                      ),
                      TextButton(
                        onPressed: () =>
                            setState(() => _filter = GroupFilter.all),
                        child: const Text('Clear filter'),
                      ),
                    ],
                  ),
                ),
              const SizedBox(height: 14),
              if (groups.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 24),
                  child: Text(
                    'No groups yet. Make one for a trip, your home, or anything '
                    'you share costs on.',
                    textAlign: TextAlign.center,
                    style: text.bodyMedium?.copyWith(
                      color: context.sq.mutedInk,
                    ),
                  ),
                )
              else if (shown.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 24),
                  child: Text(
                    _filter == GroupFilter.archived
                        ? 'No archived groups. Swipe left on a settled or empty '
                              'group to archive it.'
                        : 'No groups match this filter.',
                    textAlign: TextAlign.center,
                    style: text.bodyMedium?.copyWith(
                      color: context.sq.mutedInk,
                    ),
                  ),
                ),
            ],
          ),
        ),
        // Hold a card to drag it; it is pinned where dropped. Archived
        // groups keep their place.
        SliverPadding(
          padding: EdgeInsets.symmetric(horizontal: side),
          sliver: SliverReorderableList(
            key: const Key('groups-list'),
            itemCount: shown.length,
            proxyDecorator: liftedCard,
            onReorderItem: (from, to) => moveGroup(
              context,
              [for (final g in shown) g.summary.id],
              from,
              to,
            ),
            itemBuilder: (context, i) {
              final g = shown[i];
              final item = Padding(
                padding: EdgeInsets.only(bottom: Layout.fit(context, 12, 9)),
                child: card(g),
              );
              return archivedView
                  ? KeyedSubtree(
                      key: ValueKey('group-${g.summary.id}'),
                      child: item,
                    )
                  : ReorderableDelayedDragStartListener(
                      key: ValueKey('group-${g.summary.id}'),
                      index: i,
                      child: item,
                    );
            },
          ),
        ),
        SliverPadding(
          padding: EdgeInsets.fromLTRB(side, 0, side, 32),
          sliver: SliverList.list(
            children: [
              if (shown.any((g) => g.summary.allSquare && !g.isSettled) &&
                  _filter != GroupFilter.archived)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(
                    'Tip: swipe left on an empty group to archive it.',
                    textAlign: TextAlign.center,
                    style: text.bodySmall?.copyWith(color: context.sq.mutedInk),
                  ),
                ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                key: const Key('start-group'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: context.sq.greenDark,
                  side: BorderSide(color: context.sq.green, width: 1.5),
                ),
                onPressed: () => context.push('/new-group'),
                icon: const Icon(Icons.group_add_rounded),
                label: const Text('Start a new group'),
              ),
            ],
          ),
        ),
      ],
    );
  }

  /// Swipe right to pin (not in the Archived list). Groups where nobody owes
  /// anything (settled, or new with no expenses yet) also slide left to
  /// archive, or in the Archived view, to bring back.
  Widget _swipe(BuildContext context, GroupDetail g, bool pinned, Widget card) {
    final unarchive = g.summary.hidden;
    final repo = AppScope.of(context).repository;
    return GroupSwipe(
      key: ValueKey('swipe-${g.summary.id}'),
      pinned: pinned,
      unarchive: unarchive,
      onPin: unarchive ? null : () => repo.setPinned(g.summary.id, !pinned),
      onArchive: !g.summary.allSquare
          ? null
          : () async {
              final id = g.summary.id;
              setState(() => _swiped[id] = unarchive);
              try {
                await repo.setGroupArchived(id, !unarchive);
              } catch (_) {
                if (!mounted) return;
                setState(() => _swiped.remove(id));
                ScaffoldMessenger.of(this.context).showSnackBar(
                  SnackBar(
                    content: Text(
                      "Couldn't ${unarchive ? 'unarchive' : 'archive'} "
                      '${g.summary.name}.',
                    ),
                  ),
                );
              }
            },
      child: card,
    );
  }
}
