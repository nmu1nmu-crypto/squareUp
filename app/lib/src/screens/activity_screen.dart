import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../app_scope.dart';
import '../data/models.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/group_filter.dart';

/// Everything that happened across all groups, newest first. A dropdown
/// under the title narrows it to one group (defaults to all groups).
class ActivityScreen extends StatefulWidget {
  const ActivityScreen({super.key});

  @override
  State<ActivityScreen> createState() => _ActivityScreenState();
}

class _ActivityScreenState extends State<ActivityScreen> {
  /// The group to show, or null for all groups.
  String? _groupId;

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
          initialData: repo.loadedActivity,
          builder: (context, snap) {
            if (!snap.hasData) return LoadingOrError(snap);
            final all = snap.data!;
            if (all.isEmpty) {
              return Center(
                child: Text(
                  'Nothing here yet.',
                  style: text.bodyLarge?.copyWith(color: context.sq.mutedInk),
                ),
              );
            }
            Widget row(ActivityEntry a) {
              if (a.isDeleted) return _DeletedEntry(a);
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
                              color: context.sq.mutedInk,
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
                              color: context.sq.mutedInk,
                            ),
                          ),
                        const SizedBox(height: 2),
                        Text(
                          friendlyDate(a.date),
                          style: text.labelSmall?.copyWith(
                            color: context.sq.mutedInk,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              );
            }

            // Groups that have activity, most recently active first.
            final groups = <String, String>{
              for (final a in all) a.groupId: a.groupName,
            };
            final selected = groups.containsKey(_groupId) ? _groupId : null;
            final items = selected == null
                ? all
                : [
                    for (final a in all)
                      if (a.groupId == selected) a,
                  ];

            return ListView(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 32),
              children: [
                Align(
                  alignment: Alignment.centerLeft,
                  child: GroupFilter(
                    key: const Key('activity-group-filter'),
                    groups: groups,
                    selected: selected,
                    onChanged: (id) => setState(() => _groupId = id),
                  ),
                ),
                const SizedBox(height: 12),
                DatedTimeline(
                  key: ValueKey(selected),
                  items: [for (final a in items) (a.date, row(a))],
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// The note the server puts on an expense whose booking was cancelled by
/// email (import_booking_email).
const cancelledBookingNote = 'Booking cancelled';

/// A deleted expense: crossed out and faded, counted nowhere. Hover (or long
/// press) shows who deleted it; tapping opens the details.
class _DeletedEntry extends StatelessWidget {
  const _DeletedEntry(this.a);
  final ActivityEntry a;

  String get _who => a.deletedBy == 'You' ? 'you' : (a.deletedBy ?? 'someone');

  String? get _note {
    final n = a.deletedNote?.trim();
    return n == null || n.isEmpty ? null : n;
  }

  /// Crossed out by the venue's cancellation email.
  bool get _cancelled => _note == cancelledBookingNote;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final muted = context.sq.mutedInk;
    final struck = TextDecoration.lineThrough;
    return Tooltip(
      message:
          '${_cancelled ? 'Booking cancelled' : 'Deleted by $_who'} · '
          '${friendlyDate(a.deletedAt!)}'
          '${_note == null ? '' : '\n“$_note”'}',
      child: SoftCard(
        key: Key('deleted-${a.title}'),
        padding: const EdgeInsets.all(14),
        onTap: () => _showDetails(context),
        child: Row(
          children: [
            Opacity(
              opacity: 0.45,
              child: CategoryTile(a.icon, a.color, size: 46),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          a.title,
                          style: text.titleMedium?.copyWith(
                            color: muted,
                            decoration: struck,
                            decorationColor: muted,
                          ),
                        ),
                      ),
                      if (_note != null)
                        Padding(
                          padding: const EdgeInsets.only(left: 6),
                          child: Icon(
                            Icons.sticky_note_2_outlined,
                            key: const Key('deleted-note-icon'),
                            size: 16,
                            color: context.sq.owe,
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${a.subtitle} · ${a.groupName}',
                    style: text.bodySmall?.copyWith(
                      color: muted,
                      decoration: struck,
                      decorationColor: muted,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                _DeletedTag(
                  label: _cancelled ? 'Cancelled booking' : 'Deleted',
                ),
                const SizedBox(height: 4),
                Text(
                  friendlyDate(a.date),
                  style: text.labelSmall?.copyWith(color: muted),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  void _showDetails(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final muted = context.sq.mutedInk;
    showModalBottomSheet<void>(
      context: context,
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Opacity(
                    opacity: 0.45,
                    child: CategoryTile(a.icon, a.color, size: 52),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Text(
                      a.title,
                      style: text.titleLarge?.copyWith(
                        decoration: TextDecoration.lineThrough,
                      ),
                    ),
                  ),
                  if (a.amount != null)
                    Text(
                      a.amount!.format(),
                      style: text.titleLarge?.copyWith(
                        color: muted,
                        decoration: TextDecoration.lineThrough,
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Icon(
                    Icons.delete_outline_rounded,
                    size: 20,
                    color: context.sq.owe,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Deleted by $_who · '
                      '${friendlyDate(a.deletedAt!)}',
                      key: const Key('deleted-by'),
                      style: text.titleSmall?.copyWith(color: context.sq.owe),
                    ),
                  ),
                ],
              ),
              if (_note != null) ...[
                const SizedBox(height: 10),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.sticky_note_2_outlined, size: 20, color: muted),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _note!,
                        key: const Key('deleted-note'),
                        style: text.bodyMedium,
                      ),
                    ),
                  ],
                ),
              ],
              const SizedBox(height: 8),
              Text(
                '${a.subtitle} in ${a.groupName}. It no longer counts '
                "towards anyone's balance.",
                style: text.bodyMedium?.copyWith(color: muted),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DeletedTag extends StatelessWidget {
  const _DeletedTag({this.label = 'Deleted'});
  final String label;

  @override
  Widget build(BuildContext context) {
    final owe = context.sq.owe;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: owe.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: Theme.of(context).textTheme.labelSmall
            ?.copyWith(color: owe, fontWeight: FontWeight.w700),
      ),
    );
  }
}
