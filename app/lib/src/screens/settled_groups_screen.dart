import 'package:material_ui/material_ui.dart';

import '../app_scope.dart';
import '../data/models.dart';
import '../data/repository.dart';
import '../theme.dart';
import '../widgets/common.dart';

/// Profile → Settled groups.
///
/// Settled groups (everyone has paid) can be archived in one go, or deleted
/// for good. Archived settled groups and their expenses and payments are
/// hidden from every screen (Home, Groups, Activity, Search, Spending, the
/// bell, Add Expense). The Archived section brings back all of them or the
/// ones ticked, with their expenses.
class SettledGroupsScreen extends StatefulWidget {
  const SettledGroupsScreen({super.key});

  @override
  State<SettledGroupsScreen> createState() => _SettledGroupsScreenState();
}

class _SettledGroupsScreenState extends State<SettledGroupsScreen> {
  var _delete = false;
  var _busy = false;

  /// Archived groups ticked to bring back.
  final _picked = <String>{};

  @override
  Widget build(BuildContext context) {
    final repo = AppScope.of(context).repository;
    return Scaffold(
      appBar: AppBar(title: const Text('Settled groups')),
      body: ListenableBuilder(
        listenable: repo,
        builder: (context, _) => FutureBuilder<List<GroupDetail>>(
          future: repo.loadAllGroups(),
          builder: (context, snap) {
            if (!snap.hasData) return LoadingOrError(snap);
            return _body(context, repo, snap.data!);
          },
        ),
      ),
    );
  }

  Widget _body(
    BuildContext context,
    SquaredRepository repo,
    List<GroupDetail> groups,
  ) {
    final text = Theme.of(context).textTheme;
    final sq = context.sq;
    final open = [
      for (final g in groups)
        if (g.isSettled && !g.summary.archived) g,
    ];
    final archived = [
      for (final g in groups)
        if (g.summary.hidden) g,
    ];
    _picked.retainAll(archived.map((g) => g.summary.id));
    // Deleting also covers settled groups already archived.
    final targets = _delete
        ? [...open, ...archived.where((g) => g.isSettled)]
        : open;
    final shared = targets.where((g) => !g.onlyMe).length;

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
      children: [
        Text(
          'Groups where everyone has paid. Archive them so they and their '
          'expenses no longer show on Home, Groups, Activity, Search or '
          'Spending. Groups where someone still owes stay where they are.',
          style: text.bodyMedium?.copyWith(color: sq.mutedInk),
        ),
        const SizedBox(height: 16),
        Text('Settled', style: text.titleMedium),
        const SizedBox(height: 8),
        if (open.isEmpty)
          SoftCard(
            child: Text(
              archived.isEmpty
                  ? 'You have no settled groups right now.'
                  : 'All your settled groups are archived.',
              key: const Key('no-settled-groups'),
              style: text.bodyLarge,
            ),
          )
        else
          SoftCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                for (final g in open)
                  _GroupRow(g, key: Key('settled-${g.summary.id}')),
              ],
            ),
          ),
        if (open.isNotEmpty || archived.any((g) => g.isSettled)) ...[
          const SizedBox(height: 16),
          SoftCard(
            padding: EdgeInsets.zero,
            child: RadioGroup<bool>(
              groupValue: _delete,
              onChanged: (v) => setState(() => _delete = v ?? false),
              child: Column(
                children: [
                  RadioListTile<bool>(
                    key: const Key('settled-mode-archive'),
                    value: false,
                    title: const Text('Archive'),
                    subtitle: const Text(
                      'Hidden from every screen, with their expenses and '
                      'payments. Bring them back below any time.',
                    ),
                  ),
                  RadioListTile<bool>(
                    key: const Key('settled-mode-delete'),
                    value: true,
                    title: const Text('Delete permanently'),
                    subtitle: const Text(
                      'Removes settled groups, archived ones too, with all '
                      'their expenses, payments and photos. This cannot be '
                      'undone.',
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (_delete && shared > 0) ...[
            const SizedBox(height: 12),
            Text(
              shared == 1
                  ? '1 group is shared with other people on squareUp, so it '
                        'will be archived instead. Their history stays theirs.'
                  : '$shared groups are shared with other people on '
                        'squareUp, so they will be archived instead. Their '
                        'history stays theirs.',
              key: const Key('settled-shared-note'),
              style: text.bodySmall?.copyWith(color: sq.mutedInk),
            ),
          ],
          const SizedBox(height: 16),
          FilledButton(
            key: const Key('settled-apply'),
            style: _delete
                ? FilledButton.styleFrom(backgroundColor: sq.owe)
                : null,
            onPressed: _busy || targets.isEmpty
                ? null
                : () => _apply(repo, targets.length),
            child: Text(_buttonLabel(targets.length)),
          ),
        ],
        const SizedBox(height: 28),
        Row(
          children: [
            Expanded(child: Text('Archived', style: text.titleMedium)),
            if (archived.length > 1)
              TextButton(
                key: const Key('archived-select-all'),
                onPressed: () => setState(() {
                  _picked.length == archived.length
                      ? _picked.clear()
                      : _picked.addAll(archived.map((g) => g.summary.id));
                }),
                child: Text(
                  _picked.length == archived.length
                      ? 'Clear selection'
                      : 'Select all',
                ),
              ),
          ],
        ),
        const SizedBox(height: 8),
        if (archived.isEmpty)
          SoftCard(
            child: Text(
              'Nothing archived.',
              key: const Key('no-archived-groups'),
              style: text.bodyLarge,
            ),
          )
        else ...[
          SoftCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                for (final g in archived)
                  _GroupRow(
                    g,
                    key: Key('archived-${g.summary.id}'),
                    checked: _picked.contains(g.summary.id),
                    onChanged: (v) => setState(
                      () => v
                          ? _picked.add(g.summary.id)
                          : _picked.remove(g.summary.id),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  key: const Key('unarchive-selected'),
                  onPressed: _busy || _picked.isEmpty
                      ? null
                      : () => _unarchive(repo, _picked.toList()),
                  child: Text(
                    _picked.isEmpty
                        ? 'Unarchive selected'
                        : 'Unarchive ${_picked.length}',
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: FilledButton(
                  key: const Key('unarchive-all'),
                  onPressed: _busy
                      ? null
                      : () => _unarchive(repo, [
                          for (final g in archived) g.summary.id,
                        ]),
                  child: const Text('Unarchive all'),
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }

  String _buttonLabel(int count) {
    final groups = count == 1 ? '1 group' : '$count groups';
    if (count == 0) return 'Nothing to archive';
    return _delete ? 'Delete $groups' : 'Archive $groups';
  }

  Future<void> _unarchive(SquaredRepository repo, List<String> ids) async {
    setState(() => _busy = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await repo.unarchiveGroups(ids);
      _picked.removeAll(ids);
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            ids.length == 1
                ? '1 group is back, with its expenses'
                : '${ids.length} groups are back, with their expenses',
          ),
        ),
      );
    } catch (_) {
      messenger.showSnackBar(
        const SnackBar(content: Text("Couldn't unarchive. Please try again.")),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _apply(SquaredRepository repo, int count) async {
    if (_delete) {
      final sure = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(
            count == 1
                ? 'Delete 1 settled group?'
                : 'Delete $count settled groups?',
          ),
          content: const Text(
            'Their expenses, payments and photos are deleted for good. This '
            'cannot be undone.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            TextButton(
              key: const Key('confirm-delete-settled'),
              style: TextButton.styleFrom(foregroundColor: context.sq.owe),
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Delete'),
            ),
          ],
        ),
      );
      if (sure != true || !mounted) return;
    }
    setState(() => _busy = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final done = await repo.clearSettledGroups(delete: _delete);
      messenger.showSnackBar(SnackBar(content: Text(_summary(done))));
    } catch (_) {
      messenger.showSnackBar(
        const SnackBar(content: Text("Couldn't tidy up. Please try again.")),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  static String _summary(SettledCleanup done) {
    String n(int c) => c == 1 ? '1 group' : '$c groups';
    final parts = [
      if (done.deleted > 0) '${n(done.deleted)} deleted',
      if (done.archived > 0) '${n(done.archived)} archived',
    ];
    return parts.isEmpty ? 'Nothing to tidy up' : parts.join(', ');
  }
}

/// One group: cover, name, and how many expenses and payments it holds.
/// With [onChanged], a tick box to pick it.
class _GroupRow extends StatelessWidget {
  const _GroupRow(this.g, {super.key, this.checked = false, this.onChanged});
  final GroupDetail g;
  final bool checked;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    final e = g.expenses.length;
    final p = g.payments.length;
    final pick = onChanged;
    return ListTile(
      onTap: pick == null ? null : () => pick(!checked),
      leading: SizedBox.square(
        dimension: 40,
        child: GroupCover(
          kind: g.summary.kind,
          image: g.summary.image,
          borderRadius: BorderRadius.circular(10),
        ),
      ),
      title: Text(g.summary.name),
      subtitle: Text(
        [
          '$e ${e == 1 ? 'expense' : 'expenses'}',
          if (p > 0) '$p ${p == 1 ? 'payment' : 'payments'}',
        ].join(' · '),
      ),
      trailing: pick == null
          ? null
          : Checkbox(value: checked, onChanged: (v) => pick(v ?? false)),
    );
  }
}
