import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import 'package:squared_core/squared_core.dart';

import '../app_scope.dart';
import '../auth/sign_in_screen.dart' show SquaredLogo;
import '../data/models.dart';
import '../data/repository.dart';
import '../theme.dart';
import '../widgets/common.dart';

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    return Scaffold(
      appBar: AppBar(
        title: const Row(
          mainAxisSize: MainAxisSize.min,
          children: [SquaredLogo(size: 36), SizedBox(width: 10), Wordmark()],
        ),
        actions: [
          IconButton(
            tooltip: 'Sign out',
            icon: const Icon(Icons.logout_rounded),
            onPressed: scope.auth.signOut,
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => context.push('/add'),
        icon: const Icon(Icons.add_rounded),
        label: const Text('Add expense'),
      ),
      body: ListenableBuilder(
        listenable: scope.repository,
        builder: (context, _) => FutureBuilder<List<GroupSummary>>(
          future: scope.repository.loadGroups(),
          builder: (context, snap) {
            if (!snap.hasData) return LoadingOrError(snap);
            return _HomeBody(groups: snap.data!);
          },
        ),
      ),
    );
  }
}

class _HomeBody extends StatelessWidget {
  const _HomeBody({required this.groups});
  final List<GroupSummary> groups;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    final overall = OverallBalance.from(groups);

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 120),
      children: [
        SoftCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Overall balance',
                style: text.bodyMedium?.copyWith(color: muted),
              ),
              const SizedBox(height: 6),
              if (overall.isEmpty)
                Text('All settled up', style: text.headlineSmall)
              else
                for (final b in overall)
                  BalanceText(b.net, style: text.displaySmall),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: _Stat(
                      label: 'You are owed',
                      values: [for (final b in overall) b.owedToMe],
                    ),
                  ),
                  Expanded(
                    child: _Stat(
                      label: 'You owe',
                      values: [for (final b in overall) -b.iOwe],
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 28),
        Text('Your groups', style: text.titleMedium),
        const SizedBox(height: 12),
        if (groups.isEmpty)
          Padding(
            padding: const EdgeInsets.all(24),
            child: Text(
              'No groups yet. Create one for your next trip or your house bills.',
              style: text.bodyMedium?.copyWith(color: muted),
            ),
          ),
        for (final g in groups) ...[
          SoftCard(
            padding: const EdgeInsets.all(16),
            onTap: () => context.push('/groups/${g.id}'),
            child: Row(
              children: [
                EmojiTile(g.emoji ?? g.name.characters.first.toUpperCase()),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(g.name, style: text.titleMedium),
                      Text(
                        '${g.memberCount} people',
                        style: text.bodySmall?.copyWith(color: muted),
                      ),
                    ],
                  ),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: g.myBalances.isEmpty
                      ? [
                          Text(
                            'settled',
                            style: text.bodyMedium?.copyWith(color: muted),
                          ),
                        ]
                      : [for (final b in g.myBalances) BalanceText(b)],
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
        ],
      ],
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({required this.label, required this.values});
  final String label;
  final List<Money> values;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: text.bodySmall?.copyWith(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 2),
        if (values.every((v) => v.isZero)) Text('—', style: text.titleMedium),
        for (final v in values)
          if (!v.isZero) BalanceText(v, signed: false),
      ],
    );
  }
}
