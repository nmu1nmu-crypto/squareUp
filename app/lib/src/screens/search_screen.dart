import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../app_scope.dart';
import '../data/models.dart';
import '../theme.dart';
import '../widgets/common.dart';

/// Finds expenses and payments across every group.
class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key});

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  List<ActivityEntry>? _all;
  String _query = '';

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_all == null) {
      AppScope.of(context).repository.loadActivity().then((a) {
        // Deleted expenses only show in Activity, not in search.
        final live = [
          for (final e in a)
            if (!e.isDeleted) e,
        ];
        if (mounted) setState(() => _all = live);
      });
    }
  }

  bool _matches(ActivityEntry a) {
    final words = _query.toLowerCase().split(RegExp(r'\s+'))
      ..removeWhere((w) => w.isEmpty);
    final hay = [
      a.title,
      a.subtitle,
      a.groupName,
      a.search,
      a.amount?.format() ?? '',
    ].join(' ').toLowerCase();
    return words.every(hay.contains);
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final all = _all;
    final results = all == null || _query.trim().isEmpty
        ? const <ActivityEntry>[]
        : all.where(_matches).toList();

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        centerTitle: false,
        title: Padding(
          padding: const EdgeInsets.only(right: 16),
          child: TextField(
            key: const Key('search-field'),
            autofocus: true,
            textInputAction: TextInputAction.search,
            decoration: const InputDecoration(
              hintText: 'Search expenses, notes, groups',
              prefixIcon: Icon(Icons.search_rounded),
              isDense: true,
            ),
            onChanged: (v) => setState(() => _query = v),
          ),
        ),
      ),
      body: all == null
          ? const Center(child: CircularProgressIndicator())
          : _query.trim().isEmpty
          ? Center(
              child: Text(
                'Search by name, note, category, group or amount.',
                style: text.bodyMedium?.copyWith(color: context.sq.mutedInk),
              ),
            )
          : results.isEmpty
          ? Center(
              child: Text(
                'Nothing found for "$_query".',
                style: text.bodyMedium?.copyWith(color: context.sq.mutedInk),
              ),
            )
          : ListView.separated(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
              itemCount: results.length,
              separatorBuilder: (_, _) => const SizedBox(height: 10),
              itemBuilder: (context, i) {
                final a = results[i];
                return SoftCard(
                  padding: const EdgeInsets.all(14),
                  onTap: () => context.go('/groups/${a.groupId}'),
                  child: Row(
                    children: [
                      CategoryTile(a.icon, a.color, size: 44),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(a.title, style: text.titleMedium),
                            Text(
                              '${a.groupName} · ${friendlyDate(a.date)}',
                              style: text.bodySmall?.copyWith(
                                color: context.sq.mutedInk,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (a.amount != null)
                        Text(
                          a.amount!.format(),
                          style: text.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                    ],
                  ),
                );
              },
            ),
    );
  }
}
