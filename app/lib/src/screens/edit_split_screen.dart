import 'package:material_ui/material_ui.dart';
import 'package:squared_core/squared_core.dart';

import '../app_scope.dart';
import '../data/models.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'add_expense_screen.dart' show SplitMethodToggle;
import 'split_draft.dart';

/// Expense details → "Edit split": who an expense is split between and how.
///
/// For when the usual people didn't all take part, or someone else came
/// along (a fifth padel player). The amount and who paid stay as they are.
class EditSplitScreen extends StatefulWidget {
  const EditSplitScreen({
    super.key,
    required this.groupId,
    required this.expenseId,
  });

  final String groupId;
  final String expenseId;

  @override
  State<EditSplitScreen> createState() => _EditSplitScreenState();
}

class _EditSplitScreenState extends State<EditSplitScreen> {
  ExpenseSplit? _split;
  List<Member> _members = const [];
  SplitDraft? _draft;
  final _controllers = <String, TextEditingController>{};
  Object? _error;
  bool _saving = false;

  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    _load();
  }

  @override
  void dispose() {
    for (final c in _controllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    final repo = AppScope.of(context).repository;
    try {
      final results = await Future.wait([
        repo.loadExpenseSplit(widget.groupId, widget.expenseId),
        repo.loadGroup(widget.groupId),
      ]);
      final split = results[0] as ExpenseSplit;
      final group = results[1] as GroupDetail;
      final currency = split.amount.currency;
      // The toggle offers Equal, By % and Custom. A split by shares opens
      // as Custom, with each person's amount.
      final method = split.method == SplitMethod.shares
          ? SplitMethod.exact
          : split.method;
      final inputs = <String, String>{
        for (final e in split.owed.entries)
          e.key: switch (method) {
            SplitMethod.percentage => Money(
              split.inputs[e.key] ?? 0,
              'XXX',
            ).toDecimalString(),
            SplitMethod.exact => Money(e.value, currency).toDecimalString(),
            _ => '',
          },
      };
      final members = group.members;
      setState(() {
        _split = split;
        _members = members;
        _draft = SplitDraft(
          currency: currency,
          amountText: split.amount.toDecimalString(),
          method: method,
          participants: [
            for (final m in members)
              if (split.owed.containsKey(m.id)) m.id,
          ],
          payers: split.paid.keys.toList(),
          payerInputs: {
            for (final p in split.paid.entries)
              p.key: Money(p.value, currency).toDecimalString(),
          },
          inputs: inputs,
        );
        for (final e in inputs.entries) {
          _controller(e.key).text = e.value;
        }
      });
    } catch (e) {
      setState(() => _error = e);
    }
  }

  TextEditingController _controller(String memberId) =>
      _controllers.putIfAbsent(memberId, TextEditingController.new);

  void _toggle(String memberId, bool on) {
    final d = _draft!;
    setState(() {
      if (on) {
        // Keep the group's member order: it decides who gets a spare penny.
        final ids = {...d.participants, memberId};
        d.participants = [
          for (final m in _members)
            if (ids.contains(m.id)) m.id,
        ];
      } else {
        d.participants = [...d.participants]..remove(memberId);
      }
    });
  }

  void _setMethod(SplitMethod method) {
    final d = _draft!;
    final shown = d.compute();
    setState(() {
      d.method = method;
      // Start from what each person owes now, so switching is a small edit.
      for (final p in d.participants) {
        final owed = shown.isValid ? shown.owed[p] ?? 0 : 0;
        final text = switch (method) {
          SplitMethod.exact => Money(owed, d.currency).toDecimalString(),
          SplitMethod.percentage when shown.isValid && shown.total > 0 => Money(
            (owed * 10000 / shown.total).round(),
            'XXX',
          ).toDecimalString(),
          _ => '',
        };
        d.inputs[p] = text;
        _controller(p).text = text;
      }
    });
  }

  Future<void> _addSomeone() async {
    final name = await showDialog<String>(
      context: context,
      builder: (context) => const _NameDialog(),
    );
    if (name == null || name.trim().isEmpty || !mounted) return;
    final repo = AppScope.of(context).repository;
    final before = {for (final m in _members) m.id};
    try {
      await repo.addMember(widget.groupId, name.trim());
      final group = await repo.loadGroup(widget.groupId);
      final added = group.members.where((m) => !before.contains(m.id));
      setState(() {
        _members = group.members;
        if (added.isNotEmpty) {
          final id = added.last.id;
          final d = _draft!;
          d.inputs[id] = '';
          _controller(id).text = '';
          _toggle(id, true);
        }
      });
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text("Couldn't add $name: $e")));
    }
  }

  Future<void> _save() async {
    final d = _draft!;
    final result = d.compute();
    if (!result.isValid) return;
    setState(() => _saving = true);
    try {
      await AppScope.of(context).repository.updateExpenseSplit(
        widget.groupId,
        widget.expenseId,
        method: d.method,
        owed: result.owed,
        inputs: result.inputs,
      );
      if (!mounted) return;
      final messenger = ScaffoldMessenger.of(context);
      Navigator.of(context).pop();
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            'Split updated: ${result.owed.length} '
            '${result.owed.length == 1 ? 'person' : 'people'}',
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text("Couldn't save: $e")));
    }
  }

  @override
  Widget build(BuildContext context) {
    final split = _split;
    final d = _draft;
    final result = d?.compute();
    return Scaffold(
      appBar: AppBar(title: const Text('Edit split')),
      body: split == null || d == null
          ? (_error != null
                ? LoadingOrError(
                    AsyncSnapshot.withError(ConnectionState.done, _error!),
                  )
                : const Center(child: CircularProgressIndicator()))
          : ListView(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 120),
              children: [
                _Header(split: split, members: _members),
                const SizedBox(height: 20),
                SplitMethodToggle(value: d.method, onChanged: _setMethod),
                const SizedBox(height: 12),
                for (final m in _members)
                  _MemberRow(
                    key: ValueKey('split-member-${m.id}'),
                    member: m,
                    selected: d.participants.contains(m.id),
                    method: d.method,
                    owed: result != null && result.isValid
                        ? Money(result.owed[m.id] ?? 0, d.currency)
                        : null,
                    controller: _controller(m.id),
                    onSelected: (on) => _toggle(m.id, on),
                    onChanged: (v) => setState(() => d.inputs[m.id] = v),
                  ),
                ListTile(
                  key: const Key('split-add-someone'),
                  contentPadding: EdgeInsets.zero,
                  leading: CircleAvatar(
                    radius: 18,
                    backgroundColor: context.sq.canvas,
                    child: Icon(
                      Icons.person_add_alt_1_rounded,
                      color: context.sq.green,
                      size: 20,
                    ),
                  ),
                  title: const Text('Add someone else'),
                  subtitle: const Text(
                    'Someone not in the group yet, like a guest player',
                  ),
                  onTap: _addSomeone,
                ),
              ],
            ),
      bottomNavigationBar: d == null
          ? null
          : SafeArea(
              minimum: const EdgeInsets.fromLTRB(20, 8, 20, 16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (result != null && !result.isValid)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Text(
                        result.error!,
                        key: const Key('split-error'),
                        style: TextStyle(color: context.sq.owe),
                      ),
                    ),
                  SizedBox(
                    width: double.infinity,
                    height: 52,
                    child: FilledButton(
                      key: const Key('split-save'),
                      onPressed: _saving || result == null || !result.isValid
                          ? null
                          : _save,
                      child: Text(_saving ? 'Saving…' : 'Save split'),
                    ),
                  ),
                ],
              ),
            ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.split, required this.members});
  final ExpenseSplit split;
  final List<Member> members;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final names = [
      for (final m in members)
        if (split.paid.containsKey(m.id)) m.isMe ? 'You' : m.name,
    ];
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(split.description, style: text.titleLarge),
              const SizedBox(height: 2),
              Text(
                'Paid by ${names.isEmpty ? 'someone' : names.join(' and ')}',
                style: text.bodySmall?.copyWith(color: context.sq.mutedInk),
              ),
            ],
          ),
        ),
        Text(split.amount.format(), style: text.titleLarge),
      ],
    );
  }
}

class _MemberRow extends StatelessWidget {
  const _MemberRow({
    super.key,
    required this.member,
    required this.selected,
    required this.method,
    required this.owed,
    required this.controller,
    required this.onSelected,
    required this.onChanged,
  });

  final Member member;
  final bool selected;
  final SplitMethod method;
  final Money? owed;
  final TextEditingController controller;
  final ValueChanged<bool> onSelected;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final typed = selected && method != SplitMethod.equal;
    return InkWell(
      onTap: () => onSelected(!selected),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          children: [
            Checkbox(value: selected, onChanged: (v) => onSelected(v ?? false)),
            MemberAvatar(member, radius: 16),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                member.isMe ? '${member.name} (you)' : member.name,
                style: text.bodyLarge,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            if (typed)
              SizedBox(
                width: 96,
                child: TextField(
                  key: Key('split-input-${member.id}'),
                  controller: controller,
                  onChanged: onChanged,
                  textAlign: TextAlign.end,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: requiredDecoration(
                    context,
                    InputDecoration(
                      isDense: true,
                      suffixText: method == SplitMethod.percentage ? '%' : null,
                    ),
                    missing: controller.text.trim().isEmpty,
                  ),
                ),
              )
            else if (selected && owed != null)
              Text(
                owed!.format(),
                style: text.bodyLarge?.copyWith(fontWeight: FontWeight.w600),
              )
            else if (!selected)
              Text(
                'Not in',
                style: text.bodySmall?.copyWith(color: context.sq.mutedInk),
              ),
          ],
        ),
      ),
    );
  }
}

class _NameDialog extends StatefulWidget {
  const _NameDialog();

  @override
  State<_NameDialog> createState() => _NameDialogState();
}

class _NameDialogState extends State<_NameDialog> {
  final _name = TextEditingController();

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Add someone else'),
      content: RequiredListener(
        controller: _name,
        builder: (context, missing) => TextField(
          key: const Key('split-new-name'),
          controller: _name,
          autofocus: true,
          textCapitalization: TextCapitalization.words,
          decoration: requiredDecoration(
            context,
            const InputDecoration(labelText: 'Name'),
            missing: missing,
          ),
          onSubmitted: (v) => Navigator.of(context).pop(v),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const Key('split-new-add'),
          onPressed: () => Navigator.of(context).pop(_name.text),
          child: const Text('Add'),
        ),
      ],
    );
  }
}
