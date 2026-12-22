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
/// bell, Add Expense). Each archived group has an Unarchive pill and a bin
/// to delete it for good, both behind Cancel / Confirm.
class SettledGroupsScreen extends StatefulWidget {
  const SettledGroupsScreen({super.key});

  @override
  State<SettledGroupsScreen> createState() => _SettledGroupsScreenState();
}

class _SettledGroupsScreenState extends State<SettledGroupsScreen> {
  var _delete = false;
  var _busy = false;

  @override
  Widget build(BuildContext context) {
    final repo = AppScope.of(context).repository;
    return Scaffold(
      appBar: AppBar(title: const Text('Archived groups')),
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
    // Deleting also covers settled groups already archived.
    final targets = _delete
        ? [...open, ...archived.where((g) => g.isSettled)]
        : open;
    final shared = targets
        .where((g) => !(g.onlyMe && g.summary.createdByMe))
        .length;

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
        if (open.isNotEmpty) ...[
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
                  ? '1 group is shared with other people on squareUp365, so it '
                        'will be archived instead. Their history stays theirs.'
                  : '$shared groups are shared with other people on '
                        'squareUp365, so they will be archived instead. Their '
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
        Text('Archived', style: text.titleMedium),
        const SizedBox(height: 8),
        if (archived.isEmpty)
          SoftCard(
            child: Text(
              'Nothing archived.',
              key: const Key('no-archived-groups'),
              style: text.bodyLarge,
            ),
          )
        else
          SoftCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                for (final g in archived)
                  _GroupRow(
                    g,
                    key: Key('archived-${g.summary.id}'),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        FilledButton.tonal(
                          key: Key('unarchive-${g.summary.id}'),
                          style: FilledButton.styleFrom(
                            minimumSize: const Size(0, 34),
                            padding: const EdgeInsets.symmetric(horizontal: 14),
                            textStyle: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          onPressed: _busy ? null : () => _unarchive(repo, g),
                          child: const Text('Unarchive'),
                        ),
                        // Only my own groups with nobody else on squareUp365
                        // in them can be deleted, so nobody loses history.
                        if (g.summary.createdByMe && g.onlyMe)
                          IconButton(
                            key: Key('delete-${g.summary.id}'),
                            tooltip: 'Delete permanently',
                            visualDensity: VisualDensity.compact,
                            color: sq.owe,
                            onPressed: _busy ? null : () => _deleteOne(repo, g),
                            icon: const Icon(Icons.delete_outline_rounded),
                          )
                        // Someone else's group: I can only leave it.
                        else if (!g.summary.createdByMe)
                          IconButton(
                            key: Key('leave-${g.summary.id}'),
                            tooltip: 'Leave group',
                            visualDensity: VisualDensity.compact,
                            color: sq.owe,
                            onPressed: _busy ? null : () => _leave(repo, g),
                            icon: const Icon(Icons.logout_rounded),
                          ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }

  /// Cancel / Confirm before an archived group is brought back or deleted.
  Future<bool> _confirm({
    required String title,
    required String body,
    required String action,
    bool danger = false,
  }) async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(
            key: const Key('confirm-cancel'),
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            key: const Key('confirm-ok'),
            style: danger
                ? TextButton.styleFrom(foregroundColor: context.sq.owe)
                : null,
            onPressed: () => Navigator.pop(context, true),
            child: Text(action),
          ),
        ],
      ),
    );
    return sure == true && mounted;
  }

  String _buttonLabel(int count) {
    final groups = count == 1 ? '1 group' : '$count groups';
    if (count == 0) return 'Nothing to archive';
    return _delete ? 'Delete $groups' : 'Archive $groups';
  }

  Future<void> _unarchive(SquaredRepository repo, GroupDetail g) async {
    final name = g.summary.name;
    if (!await _confirm(
      title: 'Unarchive $name?',
      body:
          '$name and its expenses will show again on Home, Groups, '
          'Activity, Search and Spending.',
      action: 'Confirm',
    )) {
      return;
    }
    await _run(
      () => repo.unarchiveGroups([g.summary.id]),
      done: '$name is back, with its expenses',
      failed: "Couldn't unarchive. Please try again.",
    );
  }

  Future<void> _leave(SquaredRepository repo, GroupDetail g) async {
    final name = g.summary.name;
    if (!await _confirm(
      title: 'Leave $name?',
      body:
          '$name will be removed from your account. Everyone else keeps it, '
          'and your past expenses stay in it under your name so their '
          'balances still add up. Only someone in the group can invite you '
          'back.',
      action: 'Confirm',
      danger: true,
    )) {
      return;
    }
    await _run(
      () => repo.leaveGroup(g.summary.id),
      done: 'You left $name',
      failed: "Couldn't leave $name. Please try again.",
    );
  }

  Future<void> _deleteOne(SquaredRepository repo, GroupDetail g) async {
    final name = g.summary.name;
    if (!await _confirm(
      title: 'Delete $name permanently?',
      body:
          'Its expenses, payments and photos are deleted for good. This '
          'cannot be undone.',
      action: 'Confirm',
      danger: true,
    )) {
      return;
    }
    await _run(
      () => repo.deleteGroup(g.summary.id),
      done: '$name deleted',
      failed: "Couldn't delete $name. Please try again.",
    );
  }

  Future<void> _run(
    Future<void> Function() action, {
    required String done,
    required String failed,
  }) async {
    setState(() => _busy = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await action();
      messenger.showSnackBar(SnackBar(content: Text(done)));
    } catch (_) {
      messenger.showSnackBar(SnackBar(content: Text(failed)));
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

/// One group: cover, name, and how many expenses and payments it holds,
/// with optional buttons on the right.
class _GroupRow extends StatelessWidget {
  const _GroupRow(this.g, {super.key, this.trailing});
  final GroupDetail g;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final e = g.expenses.length;
    final p = g.payments.length;
    return ListTile(
      contentPadding: const EdgeInsets.only(left: 16, right: 6),
      leading: SizedBox.square(
        dimension: 40,
        child: GroupCover.of(
          g.summary,
          borderRadius: BorderRadius.circular(10),
        ),
      ),
      title: Text(g.summary.name, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(
        [
          '$e ${e == 1 ? 'expense' : 'expenses'}',
          if (p > 0) '$p ${p == 1 ? 'payment' : 'payments'}',
        ].join(' · '),
      ),
      trailing: trailing,
    );
  }
}
