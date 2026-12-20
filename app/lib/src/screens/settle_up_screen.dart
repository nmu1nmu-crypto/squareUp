import 'package:material_ui/material_ui.dart';
import 'package:squared_core/squared_core.dart';

import '../app_scope.dart';
import '../data/local_prefs.dart';
import '../data/models.dart';
import '../data/repository.dart';
import '../data/settle_view.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/group_filter.dart';
import '../widgets/settle_maths.dart';
import '../widgets/settle_row.dart';
import '../widgets/settle_sheet.dart';

/// Every suggested payment I'm part of, across all groups. Laid out like
/// Activity: search in the bar, a group filter pill, then the list. "Settle
/// across groups" nets what I and each person owe in different groups into
/// one payment; it only shows when someone is in more than one of my groups
/// with money to settle. "You owe" / "Owed to you" tabs show once the list
/// is long and goes both ways.
class SettleUpScreen extends StatefulWidget {
  const SettleUpScreen({super.key});

  /// Rows needed before the "You owe" / "Owed to you" tabs appear.
  @visibleForTesting
  static int tabsFrom = 6;

  @override
  State<SettleUpScreen> createState() => _SettleUpScreenState();
}

class _SettleUpScreenState extends State<SettleUpScreen> {
  /// The group to show, or null for all groups.
  String? _groupId;

  /// 'owe' (only what I pay), 'owed' (only what I get), or null for both.
  String? _direction;
  bool _searching = false;
  final _query = TextEditingController();
  bool _across = false;
  bool _maths = false;

  @override
  void initState() {
    super.initState();
    LocalPrefs.settleShowCalculations().then((on) {
      if (mounted && on) setState(() => _maths = true);
    });
    LocalPrefs.settleAcrossGroups().then((on) {
      if (mounted && on) setState(() => _across = true);
    });
  }

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  Future<(List<PendingPayment>, SettleView)> _load(
    SquaredRepository repo,
  ) async {
    final groups = repo.loadAllGroups();
    final view = await repo.loadSettleView();
    return (PendingPayment.mine(await groups, view), view);
  }

  void _setMaths(bool on) {
    setState(() => _maths = on);
    LocalPrefs.setSettleShowCalculations(on);
  }

  void _setAcross(bool on) {
    setState(() => _across = on);
    LocalPrefs.setSettleAcrossGroups(on);
  }

  bool _matches(String q, Iterable<String> words) =>
      q.isEmpty || words.any((w) => w.toLowerCase().contains(q));

  @override
  Widget build(BuildContext context) {
    final repo = AppScope.of(context).repository;
    final text = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(
        title: _searching
            ? TextField(
                key: const Key('settle-search-field'),
                controller: _query,
                autofocus: true,
                textInputAction: TextInputAction.search,
                decoration: const InputDecoration(
                  hintText: 'Search people or groups',
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  filled: false,
                ),
                onChanged: (_) => setState(() {}),
              )
            : const Text('Settle up'),
        centerTitle: false,
        titleTextStyle: _searching ? null : text.headlineMedium,
        toolbarHeight: 68,
        actions: [
          IconButton(
            key: const Key('settle-search'),
            tooltip: _searching ? 'Close search' : 'Search',
            icon: Icon(_searching ? Icons.close_rounded : Icons.search_rounded),
            onPressed: () => setState(() {
              _searching = !_searching;
              if (!_searching) _query.clear();
            }),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: ListenableBuilder(
        listenable: repo,
        builder: (context, _) =>
            FutureBuilder<(List<PendingPayment>, SettleView)>(
              future: _load(repo),
              builder: (context, snap) {
                if (!snap.hasData) return LoadingOrError(snap);
                final (all, view) = snap.data!;
                final simplify = view.simplify;
                if (all.isEmpty) {
                  return Center(
                    child: Text(
                      "You're all squared up.",
                      style: text.bodyLarge?.copyWith(
                        color: context.sq.mutedInk,
                      ),
                    ),
                  );
                }

                final groups = <String, String>{
                  for (final p in all) p.group.summary.id: p.group.summary.name,
                };
                final selected = groups.containsKey(_groupId) ? _groupId : null;
                final inGroup = selected == null
                    ? all
                    : [
                        for (final p in all)
                          if (p.group.summary.id == selected) p,
                      ];

                // Netting only makes sense across every group.
                final (combined, single) = CombinedPayment.combine(all);
                final canCombine = selected == null && combined.isNotEmpty;
                final across = _across && canCombine;

                // Direction tabs only when the list is long and goes both ways.
                final source = [
                  if (across)
                    for (final c in combined) (c.from.isMe, c.isEven),
                  for (final p in across ? single : inGroup)
                    (p.from.isMe, false),
                ];
                final oweCount = source.where((r) => r.$1 && !r.$2).length;
                final owedCount = source.where((r) => !r.$1 && !r.$2).length;
                // A picked tab stays until it's tapped again, even once empty.
                final showTabs =
                    _direction != null ||
                    (source.length >= SettleUpScreen.tabsFrom &&
                        oweCount > 0 &&
                        owedCount > 0);
                final direction = showTabs ? _direction : null;

                final q = _query.text.trim().toLowerCase();
                bool wanted(bool iPay, {bool even = false}) =>
                    switch (direction) {
                      'owe' => iPay && !even,
                      'owed' => !iPay && !even,
                      _ => true,
                    };
                final rows = <Widget>[
                  if (across)
                    for (final c in combined)
                      if (wanted(c.from.isMe, even: c.isEven) &&
                          _matches(q, [
                            c.other.name,
                            for (final l in c.legs) l.group.summary.name,
                          ]))
                        _CombinedRow(c),
                  for (final p in across ? single : inGroup)
                    if (wanted(p.from.isMe) &&
                        _matches(q, [
                          p.from.isMe ? p.to.name : p.from.name,
                          p.group.summary.name,
                        ]))
                      SettleRow(
                        groupId: p.group.summary.id,
                        groupName: p.group.summary.name,
                        from: p.from,
                        to: p.to,
                        amount: p.amount,
                      ),
                ];

                // Groups in view, and the ones where simplifying changes
                // the payments. The rest have nothing to simplify, so their
                // calculations would only repeat the rows below.
                final inView = <String, GroupDetail>{
                  for (final p in inGroup) p.group.summary.id: p.group,
                };
                final changed = <String, GroupDetail>{
                  for (final e in inView.entries)
                    if (SettleMathsCard.simplifies(e.value, view))
                      e.key: e.value,
                };
                final nothingToSimplify = changed.isEmpty;

                // "Show calculations": one card per group simplifying changed.
                final mathsGroups = <String, GroupDetail>{
                  if (simplify && _maths)
                    for (final p in inGroup)
                      if (changed.containsKey(p.group.summary.id) &&
                          _matches(q, [
                            p.group.summary.name,
                            p.from.name,
                            p.to.name,
                          ]))
                        p.group.summary.id: p.group,
                };
                final asIs = [
                  if (simplify && _maths && !nothingToSimplify)
                    for (final g in inView.values)
                      if (!changed.containsKey(g.summary.id)) g.summary.name,
                ];

                return ListView(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 32),
                  children: [
                    Row(
                      children: [
                        GroupFilter(
                          key: const Key('settle-group-filter'),
                          groups: groups,
                          selected: selected,
                          onChanged: (id) => setState(() => _groupId = id),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    SoftCard(
                      padding: EdgeInsets.zero,
                      child: Column(
                        children: [
                          _SimplifyToggle(
                            on: simplify,
                            nothingToSimplify: nothingToSimplify,
                            onChanged: repo.setSimplifyDebts,
                          ),
                          // Only simplified payments that differ from the
                          // bills need explaining.
                          if (simplify && !nothingToSimplify) ...[
                            Divider(
                              height: 1,
                              indent: 52,
                              color: context.sq.line,
                            ),
                            _SettingRow(
                              icon: Icons.calculate_rounded,
                              title: 'Show calculations',
                              note: _maths
                                  ? 'How each group got from the bills to these '
                                        'payments.'
                                  : 'See how the bills turn into these payments.',
                              switchKey: const Key('settle-maths'),
                              noteKey: const Key('settle-maths-toggle-note'),
                              value: _maths,
                              onChanged: _setMaths,
                            ),
                          ],
                          // Only worth showing when it would change something.
                          if (canCombine) ...[
                            Divider(
                              height: 1,
                              indent: 52,
                              color: context.sq.line,
                            ),
                            _AcrossToggle(
                              on: across,
                              people: combined.length,
                              only: combined.length == 1
                                  ? combined.single
                                  : null,
                              onChanged: _setAcross,
                            ),
                          ],
                        ],
                      ),
                    ),
                    for (final g in mathsGroups.values) ...[
                      const SizedBox(height: 12),
                      SettleMathsCard(group: g, view: view),
                    ],
                    if (asIs.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: Text(
                          'Nothing to simplify in ${asIs.join(', ')}: '
                          'the payments below are straight from the bills.',
                          key: const Key('settle-maths-as-is'),
                          style: text.bodySmall?.copyWith(
                            color: context.sq.mutedInk,
                          ),
                        ),
                      ),
                    ],
                    if (showTabs) ...[
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: _DirectionTab(
                              key: const Key('settle-tab-owe'),
                              label: 'You owe',
                              count: oweCount,
                              selected: direction == 'owe',
                              onTap: () => setState(
                                () => _direction = direction == 'owe'
                                    ? null
                                    : 'owe',
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: _DirectionTab(
                              key: const Key('settle-tab-owed'),
                              label: 'Owed to you',
                              count: owedCount,
                              selected: direction == 'owed',
                              onTap: () => setState(
                                () => _direction = direction == 'owed'
                                    ? null
                                    : 'owed',
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                    const SizedBox(height: 12),
                    if (rows.isEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 24),
                        child: Text(
                          q.isNotEmpty
                              ? 'No payments match "${_query.text.trim()}".'
                              : direction == 'owe'
                              ? "You don't owe anyone. Nice."
                              : 'Nobody owes you right now.',
                          textAlign: TextAlign.center,
                          style: text.bodyMedium?.copyWith(
                            color: context.sq.mutedInk,
                          ),
                        ),
                      )
                    else
                      SoftCard(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Column(children: rows),
                      ),
                  ],
                );
              },
            ),
      ),
    );
  }
}

/// "Simplify payments" switch: fewest payments, or each debt from the bills.
class _SimplifyToggle extends StatelessWidget {
  const _SimplifyToggle({
    required this.on,
    required this.nothingToSimplify,
    required this.onChanged,
  });

  final bool on;

  /// Simplifying wouldn't change any payment in view.
  final bool nothingToSimplify;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => _SettingRow(
    icon: Icons.auto_fix_high_rounded,
    title: 'Simplify payments',
    note: nothingToSimplify
        ? 'Nothing to simplify here: the bills already need the fewest '
              'payments.'
        : on
        ? 'Fewest payments. Someone may pay a person on your behalf, so not '
              'every debt shows separately.'
        : 'Shows each person-to-person debt from the bills, as owed.',
    switchKey: const Key('settle-simplify'),
    noteKey: const Key('settle-simplify-note'),
    value: on,
    onChanged: onChanged,
  );
}

/// "Settle across groups" switch, with a line saying what it will do.
class _AcrossToggle extends StatelessWidget {
  const _AcrossToggle({
    required this.on,
    required this.people,
    this.only,
    required this.onChanged,
  });

  final bool on;
  final int people;

  /// The one person it applies to, so the note can say who and where.
  final CombinedPayment? only;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final note = on
        ? 'One payment per person, with what you owe each other offset. '
              'Recording it squares every group.'
        : only != null
        ? 'You and ${only!.other.name} owe each other in '
              '${_and([for (final l in only!.legs) l.group.summary.name])}. '
              'Combine it into one payment.'
        : 'Combine what you and $people people owe each other in '
              'different groups into one payment.';
    return _SettingRow(
      icon: Icons.merge_type_rounded,
      title: 'Settle across groups',
      note: note,
      switchKey: const Key('settle-across'),
      noteKey: const Key('settle-across-note'),
      value: on,
      onChanged: onChanged,
    );
  }
}

String _and(List<String> names) {
  final u = names.toSet().toList();
  return u.length < 2
      ? u.join()
      : '${u.sublist(0, u.length - 1).join(', ')} and ${u.last}';
}

/// Small pill tab, "You owe 2". Tapping the selected one shows everyone again.
class _DirectionTab extends StatelessWidget {
  const _DirectionTab({
    super.key,
    required this.label,
    required this.count,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final int count;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final sq = context.sq;
    final text = Theme.of(context).textTheme;
    final ink = selected ? sq.greenDark : sq.ink;
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: selected ? sq.mint : sq.card,
        shape: StadiumBorder(
          side: BorderSide(color: selected ? sq.mintStrong : sq.line),
        ),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 8, 14, 8),
            child: Text(
              '$label  $count',
              textAlign: TextAlign.center,
              style: text.titleSmall?.copyWith(
                color: ink,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Icon, title, a line of explanation, and a switch. Tapping the row flips it.
class _SettingRow extends StatelessWidget {
  const _SettingRow({
    required this.icon,
    required this.title,
    required this.note,
    required this.switchKey,
    required this.noteKey,
    required this.value,
    required this.onChanged,
  });

  final IconData icon;
  final String title;
  final String note;
  final Key switchKey;
  final Key noteKey;
  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final sq = context.sq;
    return InkWell(
      onTap: onChanged == null ? null : () => onChanged!(!value),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 10, 12),
        child: Row(
          children: [
            Icon(icon, color: onChanged == null ? sq.mutedInk : sq.greenDark),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: text.titleSmall),
                  const SizedBox(height: 2),
                  Text(
                    note,
                    key: noteKey,
                    style: text.bodySmall?.copyWith(color: sq.mutedInk),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Switch(key: switchKey, value: value, onChanged: onChanged),
          ],
        ),
      ),
    );
  }
}

/// "Sue pays You £30.00 · 2 groups   [Settle up]", with each group's part
/// underneath.
class _CombinedRow extends StatelessWidget {
  const _CombinedRow(this.c);
  final CombinedPayment c;

  String get _groupNames {
    final names = [for (final l in c.legs) l.group.summary.name];
    if (names.length == 2) return '${names[0]} and ${names[1]}';
    return '${names.take(names.length - 1).join(', ')} and ${names.last}';
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final sq = context.sq;
    String name(Member m) => m.isMe ? 'You' : m.name;
    final title = c.isEven
        ? 'You and ${c.other.name} are even'
        : '${name(c.from)} ${c.from.isMe ? 'pay' : 'pays'} ${name(c.to)}';
    final color = c.isEven
        ? sq.mutedInk
        : c.from.isMe
        ? sq.owe
        : sq.greenDark;
    return Padding(
      key: Key('settle-combined-${c.other.userId}'),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 70,
            height: 41,
            child: Stack(
              children: [
                MemberAvatar(c.from, radius: 18, ring: true),
                Positioned(
                  left: 29,
                  child: MemberAvatar(c.to, radius: 18, ring: true),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: text.titleSmall),
                Text(
                  '${c.isEven ? Money.zero(c.amount.currency).format() : c.amount.format()}'
                  ' · ${c.legs.length} groups',
                  style: text.bodySmall?.copyWith(
                    color: color,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 4),
                for (final l in c.legs)
                  Text(
                    '${l.group.summary.name}: '
                    '${l.from.isMe ? 'you owe' : 'owes you'} '
                    '${l.amount.format()}',
                    style: text.labelSmall?.copyWith(color: sq.mutedInk),
                  ),
              ],
            ),
          ),
          FilledButton.tonal(
            key: Key('settle-combined-button-${c.other.userId}'),
            style: FilledButton.styleFrom(
              minimumSize: const Size(0, 38),
              padding: const EdgeInsets.symmetric(horizontal: 14),
              backgroundColor: sq.mint,
              foregroundColor: sq.greenDark,
              textStyle: text.labelLarge?.copyWith(
                fontWeight: FontWeight.w600,
                fontSize: 14,
              ),
            ),
            onPressed: () => showSettleSheet(
              context,
              groupId: c.legs.first.group.summary.id,
              from: c.from,
              to: c.to,
              amount: c.amount,
              groupName: _groupNames,
              legs: c.legs,
            ),
            child: const Text('Settle up'),
          ),
        ],
      ),
    );
  }
}
