import 'package:material_ui/material_ui.dart';

import '../app_scope.dart';
import '../data/repository.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/settle_row.dart';

/// Every suggested payment I'm part of, across all groups.
class SettleUpScreen extends StatelessWidget {
  const SettleUpScreen({super.key});

  Future<List<PendingPayment>> _load(SquaredRepository repo) async {
    final view = await repo.loadSettleView();
    return PendingPayment.mine(await repo.loadAllGroups(), view);
  }

  @override
  Widget build(BuildContext context) {
    final repo = AppScope.of(context).repository;
    final text = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Settle up')),
      body: ListenableBuilder(
        listenable: repo,
        builder: (context, _) => FutureBuilder<List<PendingPayment>>(
          future: _load(repo),
          builder: (context, snap) {
            if (!snap.hasData) return LoadingOrError(snap);
            final items = snap.data!;
            return ListView(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
              children: [
                Text(
                  items.isEmpty
                      ? "You're all squared up. 🎉"
                      : 'The fewest payments that square everyone up. Mark one '
                            'as paid once the money has changed hands.',
                  style: text.bodyMedium?.copyWith(
                    color: SquaredColors.mutedInk,
                  ),
                ),
                const SizedBox(height: 16),
                if (items.isNotEmpty)
                  SoftCard(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Column(
                      children: [
                        for (final p in items)
                          SettleRow(
                            groupId: p.group.summary.id,
                            groupName: p.group.summary.name,
                            from: p.from,
                            to: p.to,
                            amount: p.amount,
                          ),
                      ],
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}
