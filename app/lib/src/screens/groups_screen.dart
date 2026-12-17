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
  owe('Groups you owe');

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

  Future<(List<GroupDetail>, SettleView)> _load(SquaredRepository repo) async {
    final view = await repo.loadSettleView();
    return (await repo.loadAllGroups(), view);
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
                backgroundColor: SquaredColors.mint,
                foregroundColor: SquaredColors.greenDark,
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
      final total = view.myTotal(g.summary);
      final balances = total != null ? [total] : g.summary.myBalances;
      return switch (_filter) {
        GroupFilter.all => true,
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
                                    ? SquaredColors.greenDark
                                    : SquaredColors.owe,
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
                      ? SquaredColors.mutedInk
                      : SquaredColors.green,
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
                      color: SquaredColors.mutedInk,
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
              style: text.bodyMedium?.copyWith(color: SquaredColors.mutedInk),
            ),
          )
        else if (shown.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 24),
            child: Text(
              'No groups match this filter.',
              textAlign: TextAlign.center,
              style: text.bodyMedium?.copyWith(color: SquaredColors.mutedInk),
            ),
          ),
        for (final g in shown) ...[
          GroupCard(
            group: g.summary,
            view: view,
            details: [
              for (final p in pending)
                if (p.group.summary.id == g.summary.id) p,
            ],
          ),
          const SizedBox(height: 12),
        ],
        const SizedBox(height: 8),
        OutlinedButton.icon(
          key: const Key('start-group'),
          style: OutlinedButton.styleFrom(
            foregroundColor: SquaredColors.greenDark,
            side: const BorderSide(color: SquaredColors.green, width: 1.5),
          ),
          onPressed: () => context.push('/new-group'),
          icon: const Icon(Icons.group_add_rounded),
          label: const Text('Start a new group'),
        ),
      ],
    );
  }
}
