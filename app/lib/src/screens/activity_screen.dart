import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../app_scope.dart';
import '../data/models.dart';
import '../theme.dart';
import '../widgets/common.dart';

/// Everything that happened across all groups, newest first.
class ActivityScreen extends StatelessWidget {
  const ActivityScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final repo = AppScope.of(context).repository;
    final text = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Activity'),
        centerTitle: false,
        titleTextStyle: Theme.of(context).textTheme.headlineMedium,
        toolbarHeight: 68,
        actions: [
          IconButton(
            tooltip: 'Search expenses',
            icon: const Icon(Icons.search_rounded),
            onPressed: () => context.push('/search'),
          ),
          IconButton(
            tooltip: 'Spending charts',
            icon: const Icon(Icons.bar_chart_rounded),
            onPressed: () => context.push('/spending'),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: ListenableBuilder(
        listenable: repo,
        builder: (context, _) => FutureBuilder<List<ActivityEntry>>(
          future: repo.loadActivity(),
          builder: (context, snap) {
            if (!snap.hasData) return LoadingOrError(snap);
            final items = snap.data!;
            if (items.isEmpty) {
              return Center(
                child: Text(
                  'Nothing here yet.',
                  style: text.bodyLarge?.copyWith(
                    color: SquaredColors.mutedInk,
                  ),
                ),
              );
            }
            return ListView.separated(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
              itemCount: items.length,
              separatorBuilder: (_, _) => const SizedBox(height: 10),
              itemBuilder: (context, i) {
                final a = items[i];
                return SoftCard(
                  padding: const EdgeInsets.all(14),
                  onTap: () => context.go('/groups/${a.groupId}'),
                  child: Row(
                    children: [
                      CategoryTile(a.icon, a.color, size: 46),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(a.title, style: text.titleMedium),
                            const SizedBox(height: 2),
                            Text(
                              '${a.subtitle} · ${a.groupName}',
                              style: text.bodySmall?.copyWith(
                                color: SquaredColors.mutedInk,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          if (a.effect != null)
                            BalanceText(a.effect!)
                          else
                            Text(
                              'not involved',
                              style: text.labelSmall?.copyWith(
                                color: SquaredColors.mutedInk,
                              ),
                            ),
                          const SizedBox(height: 2),
                          Text(
                            friendlyDate(a.date),
                            style: text.labelSmall?.copyWith(
                              color: SquaredColors.mutedInk,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                );
              },
            );
          },
        ),
      ),
    );
  }
}
