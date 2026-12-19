import 'package:material_ui/material_ui.dart';
import 'package:squared_core/squared_core.dart';

import '../app_scope.dart';
import '../data/local_prefs.dart';
import '../data/models.dart';
import '../data/repository.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/group_filter.dart';
import '../widgets/settle_row.dart';
import '../widgets/settle_sheet.dart';

/// Every suggested payment I'm part of, across all groups. Laid out like
/// Activity: search in the bar, a group filter pill, then the list. "Settle
/// across groups" nets what I and each person owe in different groups into
/// one payment.
class SettleUpScreen extends StatefulWidget {
  const SettleUpScreen({super.key});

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

  @override
  void initState() {
    super.initState();
    LocalPrefs.settleAcrossGroups().then((on) {
      if (mounted && on) setState(() => _across = true);
    });
  }

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  Future<(List<PendingPayment>, bool)> _load(SquaredRepository repo) async {
    final groups = repo.loadAllGroups();
    final view = await repo.loadSettleView();
    return (PendingPayment.mine(await groups, view), view.simplify);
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
        builder: (context, _) => FutureBuilder<(List<PendingPayment>, bool)>(
          future: _load(repo),
          builder: (context, snap) {
            if (!snap.hasData) return LoadingOrError(snap);
            final (all, simplify) = snap.data!;
            if (all.isEmpty) {
              return Center(
                child: Text(
                  "You're all squared up.",
                  style: text.bodyLarge?.copyWith(color: context.sq.mutedInk),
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

            final q = _query.text.trim().toLowerCase();
            bool wanted(bool iPay, {bool even = false}) => switch (_direction) {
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

            return ListView(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 32),
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    GroupFilter(
                      key: const Key('settle-group-filter'),
                      groups: groups,
                      selected: selected,
                      onChanged: (id) => setState(() => _groupId = id),
                    ),
                    GroupFilter(
                      key: const Key('settle-direction-filter'),
                      groups: const {'owe': 'You owe', 'owed': 'Owed to you'},
                      selected: _direction,
                      allLabel: 'Everyone',
                      tooltip: 'Show what you owe or are owed',
                      icon: Icons.person_rounded,
                      onChanged: (d) => setState(() => _direction = d),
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
                        onChanged: repo.setSimplifyDebts,
                      ),
                      Divider(height: 1, indent: 52, color: context.sq.line),
                      _AcrossToggle(
                        on: across,
                        people: combined.length,
                        groupPicked: selected != null,
                        onChanged: canCombine ? _setAcross : null,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                if (rows.isEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 24),
                    child: Text(
                      q.isNotEmpty
                          ? 'No payments match "${_query.text.trim()}".'
                          : _direction == 'owe'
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
  const _SimplifyToggle({required this.on, required this.onChanged});

  final bool on;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => _SettingRow(
    icon: Icons.auto_fix_high_rounded,
    title: 'Simplify payments',
    note: on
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
    required this.groupPicked,
    required this.onChanged,
  });

  final bool on;
  final int people;
  final bool groupPicked;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    final note = groupPicked
        ? 'Choose All groups to combine payments.'
        : people == 0
        ? 'Nobody you settle with is in more than one of your groups right '
              'now.'
        : on
        ? 'One payment per person, with what you owe each other offset. '
              'Recording it squares every group.'
        : 'Combine what you and ${people == 1 ? '1 person' : '$people people'} '
              'owe each other in different groups into one payment.';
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
