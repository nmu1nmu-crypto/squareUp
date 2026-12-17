import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:squared_core/squared_core.dart';

import '../app_scope.dart';
import '../data/models.dart';
import '../data/repository.dart';
import '../data/settle_view.dart';
import '../widgets/common.dart';

class GroupScreen extends StatelessWidget {
  const GroupScreen({super.key, required this.groupId});
  final String groupId;

  Future<(GroupDetail, SettleView)> _load(SquaredRepository repo) async =>
      (await repo.loadGroup(groupId), await repo.loadSettleView());

  @override
  Widget build(BuildContext context) {
    final repo = AppScope.of(context).repository;
    return ListenableBuilder(
      listenable: repo,
      builder: (context, _) => FutureBuilder<(GroupDetail, SettleView)>(
        future: _load(repo),
        builder: (context, snap) {
          if (!snap.hasData) {
            return Scaffold(appBar: AppBar(), body: LoadingOrError(snap));
          }
          return _GroupView(detail: snap.data!.$1, view: snap.data!.$2);
        },
      ),
    );
  }
}

class _GroupView extends StatelessWidget {
  const _GroupView({required this.detail, required this.view});
  final GroupDetail detail;
  final SettleView view;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    final g = detail.summary;
    final suggestions = view.suggestions(detail.balances);
    final total = view.myTotal(g);
    final converted = view.needsConversion(detail.balances.keys);

    // Expenses and payments in one timeline, newest first.
    final timeline = <(DateTime, Widget)>[
      for (final e in detail.expenses) (e.date, _ExpenseTile(e)),
      for (final p in detail.payments) (p.date, _PaymentTile(p)),
    ]..sort((a, b) => b.$1.compareTo(a.$1));

    return Scaffold(
      appBar: AppBar(title: Text(g.name)),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => context.push('/add?group=${g.id}'),
        icon: const Icon(Icons.add_rounded),
        label: const Text('Add expense'),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 120),
        children: [
          // Header: members.
          SizedBox(
            height: 64,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: detail.members.length,
              separatorBuilder: (_, _) => const SizedBox(width: 12),
              itemBuilder: (_, i) {
                final m = detail.members[i];
                return Column(
                  children: [
                    MemberAvatar(m),
                    const SizedBox(height: 4),
                    Text(
                      m.isMe ? 'You' : m.name,
                      style: text.labelSmall?.copyWith(color: muted),
                    ),
                  ],
                );
              },
            ),
          ),
          const SizedBox(height: 12),
          // Balance summary.
          SoftCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Your balance',
                  style: text.bodyMedium?.copyWith(color: muted),
                ),
                const SizedBox(height: 4),
                if (g.myBalances.isEmpty)
                  Text('All settled up', style: text.headlineSmall)
                else if (total != null) ...[
                  BalanceText(total, style: text.headlineSmall),
                  if (converted)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(
                        'Made up of ${g.myBalances.map((b) => b.format()).join(' and ')}. '
                        '${ratesNote(view)}',
                        style: text.bodySmall?.copyWith(color: muted),
                      ),
                    ),
                ] else
                  for (final b in g.myBalances)
                    BalanceText(b, style: text.headlineSmall),
              ],
            ),
          ),
          if (suggestions.isNotEmpty) ...[
            const SizedBox(height: 24),
            Text('Settle up', style: text.titleMedium),
            const SizedBox(height: 4),
            Text(
              'The fewest payments that square everyone up.',
              style: text.bodySmall?.copyWith(color: muted),
            ),
            const SizedBox(height: 12),
            SoftCard(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Column(
                children: [
                  for (final (t, currency) in suggestions)
                    _SettleRow(detail: detail, transfer: t, currency: currency),
                ],
              ),
            ),
          ],
          const SizedBox(height: 24),
          Text('Activity', style: text.titleMedium),
          const SizedBox(height: 12),
          if (timeline.isEmpty)
            Text(
              'No expenses yet.',
              style: text.bodyMedium?.copyWith(color: muted),
            )
          else
            SoftCard(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Column(children: [for (final t in timeline) t.$2]),
            ),
        ],
      ),
    );
  }
}

class _SettleRow extends StatelessWidget {
  const _SettleRow({
    required this.detail,
    required this.transfer,
    required this.currency,
  });

  final GroupDetail detail;
  final Transfer<String> transfer;
  final String currency;

  @override
  Widget build(BuildContext context) {
    final from = detail.member(transfer.from);
    final to = detail.member(transfer.to);
    final amount = Money(transfer.amount, currency);
    String name(Member m) => m.isMe ? 'You' : m.name;
    final verb = from.isMe ? 'pay' : 'pays';

    return ListTile(
      leading: MemberAvatar(from),
      title: Text('${name(from)} $verb ${name(to)}'),
      subtitle: Text(amount.format()),
      trailing: TextButton(
        onPressed: () async {
          await AppScope.of(context).repository.recordPayment(
            groupId: detail.summary.id,
            fromMemberId: from.id,
            toMemberId: to.id,
            amount: amount,
          );
          if (context.mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  'Recorded: ${name(from)} paid ${amount.format()}',
                ),
              ),
            );
          }
        },
        child: const Text('Mark as paid'),
      ),
    );
  }
}

class _ExpenseTile extends StatelessWidget {
  const _ExpenseTile(this.e);
  final ExpenseItem e;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    final involved = !e.myShare.isZero;
    return ListTile(
      leading: EmojiTile(categoryById(e.categoryId).emoji, size: 42),
      title: Text(e.description, style: text.titleMedium),
      subtitle: Text(
        '${e.iPaid ? 'You' : e.paidBy} paid ${e.amount.format()} · ${friendlyDate(e.date)}',
        style: text.bodySmall?.copyWith(color: muted),
      ),
      trailing: involved
          ? Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  e.myShare.isPositive ? 'you lent' : 'you borrowed',
                  style: text.labelSmall?.copyWith(color: muted),
                ),
                BalanceText(e.myShare, signed: false),
              ],
            )
          : Text(
              'not involved',
              style: text.labelSmall?.copyWith(color: muted),
            ),
    );
  }
}

class _PaymentTile extends StatelessWidget {
  const _PaymentTile(this.p);
  final PaymentItem p;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    String name(Member m) => m.isMe ? 'You' : m.name;
    return ListTile(
      leading: const EmojiTile('💸', size: 42),
      title: Text(
        '${name(p.from)} paid ${name(p.to)}',
        style: text.titleMedium,
      ),
      subtitle: Text(friendlyDate(p.date), style: text.bodySmall),
      trailing: Text(p.amount.format(), style: text.titleMedium),
    );
  }
}
