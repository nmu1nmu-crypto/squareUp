import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:squared_core/squared_core.dart';

import '../app_scope.dart';
import '../data/models.dart';
import '../widgets/common.dart';
import 'split_draft.dart';

const _currencies = [
  'GBP',
  'EUR',
  'USD',
  'AUD',
  'CAD',
  'CHF',
  'JPY',
  'INR',
  'AED',
  'PKR',
];

class AddExpenseScreen extends StatefulWidget {
  const AddExpenseScreen({super.key, this.groupId});

  /// Pre-selected group. If null the first group is used and can be changed.
  final String? groupId;

  @override
  State<AddExpenseScreen> createState() => _AddExpenseScreenState();
}

class _AddExpenseScreenState extends State<AddExpenseScreen> {
  List<GroupSummary>? _groups;
  GroupDetail? _group;
  SplitDraft? _draft;
  String _categoryId = 'general';
  final _description = TextEditingController();
  bool _saving = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_groups == null) _load();
  }

  Future<void> _load() async {
    final repo = AppScope.of(context).repository;
    final groups = await repo.loadGroups();
    if (!mounted) return;
    setState(() => _groups = groups);
    final id = widget.groupId ?? (groups.isEmpty ? null : groups.first.id);
    if (id != null) await _selectGroup(id);
  }

  Future<void> _selectGroup(String id) async {
    final detail = await AppScope.of(context).repository.loadGroup(id);
    if (!mounted) return;
    final active = detail.members.map((m) => m.id).toList();
    setState(() {
      _group = detail;
      _draft = SplitDraft(
        currency: detail.defaultCurrency,
        participants: active,
        payers: [detail.me?.id ?? active.first],
        amountText: _draft?.amountText ?? '',
      );
    });
  }

  @override
  void dispose() {
    _description.dispose();
    super.dispose();
  }

  Future<void> _save(SplitResult result) async {
    final g = _group!;
    final d = _draft!;
    setState(() => _saving = true);
    try {
      await AppScope.of(context).repository.addExpense(
        NewExpense(
          groupId: g.summary.id,
          description: _description.text.trim(),
          currency: d.currency,
          amountMinor: result.total,
          method: d.method,
          categoryId: _categoryId,
          paid: result.paid,
          owed: result.owed,
          inputs: result.inputs,
        ),
      );
      if (mounted) context.pop();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Could not save: $e')));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final groups = _groups;
    if (groups == null || (groups.isNotEmpty && _group == null)) {
      return Scaffold(
        appBar: AppBar(title: const Text('Add expense')),
        body: const Center(child: CircularProgressIndicator()),
      );
    }
    if (groups.isEmpty) {
      return Scaffold(
        appBar: AppBar(title: const Text('Add expense')),
        body: const Center(child: Text('Create a group first.')),
      );
    }

    final g = _group!;
    final d = _draft!;
    final result = d.compute();
    final descriptionOk = _description.text.trim().isNotEmpty;
    final text = Theme.of(context).textTheme;
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.close_rounded),
          onPressed: () => context.pop(),
        ),
        title: const Text('Add expense'),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
          children: [
            // Group picker.
            if (widget.groupId == null && groups.length > 1)
              Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: DropdownButtonFormField<String>(
                  initialValue: g.summary.id,
                  decoration: const InputDecoration(labelText: 'Group'),
                  items: [
                    for (final x in groups)
                      DropdownMenuItem(value: x.id, child: Text(x.name)),
                  ],
                  onChanged: (id) => id == null ? null : _selectGroup(id),
                ),
              ),

            // Amount.
            SoftCard(
              child: Row(
                children: [
                  DropdownButton<String>(
                    value: d.currency,
                    underline: const SizedBox.shrink(),
                    items: [
                      for (final c in {..._currencies, d.currency})
                        DropdownMenuItem(value: c, child: Text(c)),
                    ],
                    onChanged: (c) => setState(() => d.currency = c!),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextField(
                      key: const Key('amount'),
                      autofocus: true,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      style: text.displaySmall,
                      decoration: InputDecoration(
                        hintText: '0.00',
                        prefixText: currencySymbol(d.currency).trim(),
                        filled: false,
                      ),
                      onChanged: (v) => setState(() => d.amountText = v),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              key: const Key('description'),
              controller: _description,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(hintText: 'What was it for?'),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 16),

            // Category.
            SizedBox(
              height: 40,
              child: ListView(
                scrollDirection: Axis.horizontal,
                children: [
                  for (final c in categories)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ChoiceChip(
                        showCheckmark: false,
                        label: Text('${c.emoji}  ${c.name}'),
                        selected: _categoryId == c.id,
                        onSelected: (_) => setState(() => _categoryId = c.id),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 24),

            // Who paid.
            Text('Paid by', style: text.titleMedium),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final m in g.members)
                  FilterChip(
                    showCheckmark: false,
                    avatar: MemberAvatar(m, radius: 12),
                    label: Text(m.isMe ? 'You' : m.name),
                    selected: d.payers.contains(m.id),
                    onSelected: (on) => setState(() {
                      on ? d.payers.add(m.id) : d.payers.remove(m.id);
                    }),
                  ),
              ],
            ),
            if (d.payers.length > 1)
              for (final id in d.payers)
                _PersonInput(
                  member: g.member(id),
                  hint: '0.00',
                  value: d.payerInputs[id],
                  onChanged: (v) => setState(() => d.payerInputs[id] = v),
                ),
            const SizedBox(height: 24),

            // Split.
            Text('Split', style: text.titleMedium),
            const SizedBox(height: 8),
            SegmentedButton<SplitMethod>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(value: SplitMethod.equal, label: Text('Equally')),
                ButtonSegment(value: SplitMethod.percentage, label: Text('%')),
                ButtonSegment(value: SplitMethod.exact, label: Text('Exact')),
                ButtonSegment(value: SplitMethod.shares, label: Text('Shares')),
              ],
              selected: {d.method},
              onSelectionChanged: (s) => setState(() {
                d.method = s.first;
                d.inputs.clear();
              }),
            ),
            const SizedBox(height: 12),
            SoftCard(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Column(
                children: [
                  for (final m in g.members)
                    _SplitRow(
                      member: m,
                      draft: d,
                      share: result.owed[m.id],
                      onChanged: () => setState(() {}),
                    ),
                ],
              ),
            ),
            if (result.error != null && d.amountText.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(
                  result.error!,
                  style: text.bodyMedium?.copyWith(
                    color: Theme.of(context).colorScheme.error,
                  ),
                ),
              ),
            const SizedBox(height: 16),
            OutlinedButton.icon(
              onPressed: () => ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text('Receipt photos are coming soon.'),
                ),
              ),
              icon: const Icon(Icons.photo_camera_outlined),
              label: const Text('Add receipt photo'),
            ),
            const SizedBox(height: 12),
            FilledButton(
              key: const Key('save'),
              onPressed: result.isValid && descriptionOk && !_saving
                  ? () => _save(result)
                  : null,
              child: Text(_saving ? 'Saving…' : 'Save'),
            ),
            if (!descriptionOk && result.isValid)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  'Add a description to save.',
                  textAlign: TextAlign.center,
                  style: text.bodySmall?.copyWith(color: muted),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _SplitRow extends StatelessWidget {
  const _SplitRow({
    required this.member,
    required this.draft,
    required this.share,
    required this.onChanged,
  });

  final Member member;
  final SplitDraft draft;
  final int? share;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    final included = draft.participants.contains(member.id);
    final text = Theme.of(context).textTheme;
    final needsInput = draft.method != SplitMethod.equal && included;

    return ListTile(
      leading: Checkbox(
        value: included,
        onChanged: (on) {
          if (on == true) {
            // Keep the group's member order so rounding stays predictable.
            draft.participants = [
              for (final id in draft.participants.toSet()..add(member.id)) id,
            ];
          } else {
            draft.participants = [...draft.participants]..remove(member.id);
          }
          onChanged();
        },
      ),
      title: Text(member.isMe ? 'You' : member.name),
      subtitle: share == null || !included
          ? null
          : Text(Money(share!, draft.currency).format(), style: text.bodySmall),
      trailing: needsInput
          ? SizedBox(
              width: 96,
              child: TextFormField(
                initialValue: draft.inputs[member.id],
                textAlign: TextAlign.end,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: InputDecoration(
                  isDense: true,
                  hintText: switch (draft.method) {
                    SplitMethod.percentage => '%',
                    SplitMethod.shares => 'shares',
                    _ => '0.00',
                  },
                ),
                onChanged: (v) {
                  draft.inputs[member.id] = v;
                  onChanged();
                },
              ),
            )
          : null,
    );
  }
}

class _PersonInput extends StatelessWidget {
  const _PersonInput({
    required this.member,
    required this.hint,
    required this.value,
    required this.onChanged,
  });

  final Member member;
  final String hint;
  final String? value;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Row(
        children: [
          MemberAvatar(member, radius: 14),
          const SizedBox(width: 12),
          Expanded(
            child: Text(member.isMe ? 'You paid' : '${member.name} paid'),
          ),
          SizedBox(
            width: 110,
            child: TextFormField(
              initialValue: value,
              textAlign: TextAlign.end,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: InputDecoration(isDense: true, hintText: hint),
              onChanged: onChanged,
            ),
          ),
        ],
      ),
    );
  }
}
