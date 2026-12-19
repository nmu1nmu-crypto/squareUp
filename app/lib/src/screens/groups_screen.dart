import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:squared_core/squared_core.dart';

import '../app_scope.dart';
import '../data/models.dart';
import '../data/repository.dart';
import '../data/settle_view.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'home_screen.dart' show GroupCard;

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
    return (await groups, await view);
  }

  /// Already loaded by Home, so the tab opens without a spinner.
  (List<GroupDetail>, SettleView)? _ready(SquaredRepository repo) {
    final groups = repo.loadedAllGroups;
    final view = repo.loadedSettleView;
    return groups == null || view == null ? null : (groups, view);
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
        toolbarHeight: 68,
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

    final shown = groups.where(keep).toList();

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 32),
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
                            TextSpan(text: "Overall, you're all squared up"),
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
                  onPressed: () => setState(() => _filter = GroupFilter.all),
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
              style: text.bodyMedium?.copyWith(color: context.sq.mutedInk),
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
              style: text.bodyMedium?.copyWith(color: context.sq.mutedInk),
            ),
          ),
        for (final g in shown) ...[
          _swipeToArchive(
            context,
            g,
            GroupCard(
              group: g.summary,
              view: view,
              settled: g.isSettled,
              archiveHint: g.isSettled && !g.summary.hidden,
              // I'm square but others still owe: show what's outstanding.
              details: g.summary.iAmSquare
                  ? PendingPayment.inGroup(g, view)
                  : [
                      for (final p in pending)
                        if (p.group.summary.id == g.summary.id) p,
                    ],
            ),
          ),
          const SizedBox(height: 12),
        ],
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
    );
  }

  /// Groups where nobody owes anything (settled, or new with no expenses yet)
  /// slide left to archive, or in the Archived view, to bring back. Groups
  /// with money still owed don't move.
  Widget _swipeToArchive(BuildContext context, GroupDetail g, Widget card) {
    if (!g.summary.allSquare) return card;
    final unarchive = g.summary.hidden;
    final repo = AppScope.of(context).repository;
    return Dismissible(
      key: ValueKey('swipe-${g.summary.id}'),
      direction: DismissDirection.endToStart,
      background: Container(
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 24),
        decoration: BoxDecoration(
          color: context.sq.green,
          borderRadius: BorderRadius.circular(18),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              unarchive ? Icons.unarchive_rounded : Icons.archive_rounded,
              color: Colors.white,
            ),
            const SizedBox(height: 2),
            Text(
              unarchive ? 'Unarchive' : 'Archive',
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
      onDismissed: (_) async {
        final id = g.summary.id;
        setState(() => _swiped[id] = unarchive);
        await repo.setGroupArchived(id, !unarchive);
      },
      child: card,
    );
  }
}
