import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../app_scope.dart';
import '../data/models.dart';
import '../data/repository.dart';
import '../data/settle_view.dart';
import '../widgets/common.dart';
import 'home_screen.dart' show GroupCard;

class GroupsScreen extends StatelessWidget {
  const GroupsScreen({super.key});

  Future<(List<GroupSummary>, SettleView)> _load(
    SquaredRepository repo,
  ) async => (await repo.loadGroups(), await repo.loadSettleView());

  @override
  Widget build(BuildContext context) {
    final repo = AppScope.of(context).repository;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Groups'),
        centerTitle: false,
        titleTextStyle: Theme.of(context).textTheme.headlineMedium,
        toolbarHeight: 68,
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: TextButton.icon(
              key: const Key('new-group'),
              onPressed: () => context.push('/new-group'),
              icon: const Icon(Icons.add_rounded),
              label: const Text('New group'),
            ),
          ),
        ],
      ),
      body: ListenableBuilder(
        listenable: repo,
        builder: (context, _) =>
            FutureBuilder<(List<GroupSummary>, SettleView)>(
              future: _load(repo),
              builder: (context, snap) {
                if (!snap.hasData) return LoadingOrError(snap);
                final (groups, view) = snap.data!;
                if (groups.isEmpty) {
                  return Center(
                    child: Padding(
                      padding: const EdgeInsets.all(32),
                      child: FilledButton.icon(
                        onPressed: () => context.push('/new-group'),
                        icon: const Icon(Icons.add_rounded),
                        label: const Text('Create your first group'),
                      ),
                    ),
                  );
                }
                return ListView.separated(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
                  itemCount: groups.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 12),
                  itemBuilder: (_, i) =>
                      GroupCard(group: groups[i], view: view),
                );
              },
            ),
      ),
    );
  }
}
