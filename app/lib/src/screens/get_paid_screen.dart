import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../app_scope.dart';
import '../data/payout.dart';
import '../theme.dart';
import '../widgets/common.dart';

/// Profile > Get paid: the usernames and bank details friends see when they
/// settle up with me.
class GetPaidScreen extends StatelessWidget {
  const GetPaidScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final repo = AppScope.of(context).repository;
    final text = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Get paid')),
      body: ListenableBuilder(
        listenable: repo,
        builder: (context, _) => FutureBuilder<List<PayoutMethod>>(
          future: repo.loadMyPayoutMethods(),
          builder: (context, snap) {
            if (!snap.hasData) return LoadingOrError(snap);
            final mine = {for (final m in snap.data!) m.kind: m};
            return ListView(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
              children: [
                Text(
                  'When friends settle up with you, squareUp365 opens your link '
                  'with the amount filled in. The money goes straight to '
                  'you. squareUp365 never holds it.',
                  style: text.bodyMedium?.copyWith(color: context.sq.mutedInk),
                ),
                const SizedBox(height: 12),
                const _SafetyNote(),
                const SizedBox(height: 16),
                SoftCard(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Column(
                    children: [
                      for (final (i, kind) in PayoutKind.values.indexed) ...[
                        if (i > 0) const Divider(height: 1, indent: 72),
                        _KindRow(kind: kind, saved: mine[kind]),
                      ],
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// How the details are kept safe, so people feel OK adding them.
class _SafetyNote extends StatelessWidget {
  const _SafetyNote();

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Container(
      key: const Key('get-paid-safety'),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: context.sq.mint,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.lock_rounded, size: 20, color: context.sq.greenDark),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'Your bank details are encrypted and only shown to someone in '
              'your groups when they owe you money. Monzo, Revolut and '
              'PayPal usernames are visible to people in your groups. Nobody '
              'else can see any of this, and you can remove it at any time.',
              style: text.bodySmall?.copyWith(
                color: context.sq.ink,
                height: 1.4,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _KindRow extends StatelessWidget {
  const _KindRow({required this.kind, this.saved});
  final PayoutKind kind;
  final PayoutMethod? saved;

  @override
  Widget build(BuildContext context) {
    final s = saved;
    return ListTile(
      key: Key('get-paid-${kind.name}'),
      minTileHeight: 64,
      leading: Container(
        width: 40,
        height: 40,
        decoration: BoxDecoration(
          color: s == null ? context.sq.canvas : context.sq.mint,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Icon(
          payoutIcon(kind),
          size: 20,
          color: s == null ? context.sq.mutedInk : context.sq.greenDark,
        ),
      ),
      title: Text(kind.label),
      subtitle: Text(
        s?.summary ??
            (kind == PayoutKind.bank
                ? 'UK sort code and account number'
                : 'Add your ${kind.domain} username'),
      ),
      trailing: s == null
          ? Text(
              'Add',
              style: TextStyle(
                color: context.sq.green,
                fontWeight: FontWeight.w600,
              ),
            )
          : const Icon(Icons.chevron_right_rounded),
      onTap: () => editPayoutMethod(context, kind, s),
    );
  }
}

IconData payoutIcon(PayoutKind k) => switch (k) {
  PayoutKind.monzo => Icons.credit_card_rounded,
  PayoutKind.revolut => Icons.currency_exchange_rounded,
  PayoutKind.paypal => Icons.account_balance_wallet_rounded,
  PayoutKind.bank => Icons.account_balance_rounded,
};

/// Sheet to add, change or remove one way to get paid.
Future<void> editPayoutMethod(
  BuildContext context,
  PayoutKind kind,
  PayoutMethod? saved,
) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  showDragHandle: true,
  backgroundColor: context.sq.card,
  builder: (_) => _EditSheet(kind: kind, saved: saved),
);

class _EditSheet extends StatefulWidget {
  const _EditSheet({required this.kind, this.saved});
  final PayoutKind kind;
  final PayoutMethod? saved;

  @override
  State<_EditSheet> createState() => _EditSheetState();
}

class _EditSheetState extends State<_EditSheet> {
  late final _handle = TextEditingController(text: widget.saved?.handle);
  late final _name = TextEditingController(text: widget.saved?.accountName);
  late final _sort = TextEditingController(text: widget.saved?.sortCodeDisplay);
  late final _account = TextEditingController(
    text: widget.saved?.accountNumber,
  );
  final _errors = <String, String>{};
  bool _saving = false;

  bool get _bank => widget.kind == PayoutKind.bank;

  @override
  void dispose() {
    for (final c in [_handle, _name, _sort, _account]) {
      c.dispose();
    }
    super.dispose();
  }

  PayoutMethod? _validate() {
    _errors.clear();
    if (!_bank) {
      final h = PayoutMethod.cleanHandle(widget.kind, _handle.text);
      if (h == null) {
        _errors['handle'] =
            'Paste your ${widget.kind.domain} link or type just the username';
        return null;
      }
      return PayoutMethod.handle(widget.kind, h);
    }
    final name = _name.text.trim();
    final sort = _sort.text.replaceAll(RegExp(r'[\s-]'), '');
    final account = _account.text.replaceAll(RegExp(r'\s'), '');
    if (name.isEmpty) _errors['name'] = 'Enter the name on the account';
    if (!RegExp(r'^\d{6}$').hasMatch(sort)) {
      _errors['sort'] = 'Six digits, e.g. 12-34-56';
    }
    if (!RegExp(r'^\d{8}$').hasMatch(account)) {
      _errors['account'] = 'Eight digits';
    }
    if (_errors.isNotEmpty) return null;
    return PayoutMethod.bank(
      accountName: name,
      sortCode: sort,
      accountNumber: account,
    );
  }

  Future<void> _save() async {
    final m = _validate();
    setState(() {});
    if (m == null) return;
    setState(() => _saving = true);
    try {
      await AppScope.of(context).repository.savePayoutMethod(m);
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not save. Try again.')),
      );
    }
  }

  Future<void> _remove() async {
    await AppScope.of(context).repository.removePayoutMethod(widget.kind);
    if (mounted) Navigator.pop(context);
  }

  Widget _field(
    String label,
    TextEditingController c, {
    required String key,
    String? hint,
    String? prefix,
    String? helper,
    TextInputType? keyboard,
    List<TextInputFormatter>? formatters,
    bool autofocus = false,
  }) {
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: text.titleSmall),
          const SizedBox(height: 6),
          TextField(
            key: Key('payout-$key'),
            controller: c,
            autofocus: autofocus,
            autocorrect: false,
            keyboardType: keyboard,
            inputFormatters: formatters,
            decoration: InputDecoration(
              hintText: hint,
              prefixText: prefix,
              helperText: helper ?? ' ',
              errorText: _errors[key],
            ),
            onChanged: (value) {
              // A pasted link or share text becomes just the username.
              if (key == 'handle' && RegExp(r'[/:\s]').hasMatch(value)) {
                final h = PayoutMethod.cleanHandle(widget.kind, value);
                if (h != null) {
                  c.value = TextEditingValue(
                    text: h,
                    selection: TextSelection.collapsed(offset: h.length),
                  );
                }
              }
              if (_errors.remove(key) != null) setState(() {});
            },
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final k = widget.kind;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        20,
        0,
        20,
        16 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(k.label, style: text.titleLarge),
            const SizedBox(height: 16),
            if (!_bank)
              _field(
                'Username',
                _handle,
                key: 'handle',
                prefix: k.domain,
                hint: 'yourname',
                helper: 'Paste your ${k.domain} link or type the username',
                autofocus: widget.saved == null,
              )
            else ...[
              _field(
                'Name on the account',
                _name,
                key: 'name',
                hint: 'Alex Smith',
                autofocus: widget.saved == null,
              ),
              _field(
                'Sort code',
                _sort,
                key: 'sort',
                hint: '12-34-56',
                keyboard: TextInputType.number,
                formatters: [
                  FilteringTextInputFormatter.allow(RegExp(r'[0-9-]')),
                  LengthLimitingTextInputFormatter(8),
                ],
              ),
              _field(
                'Account number',
                _account,
                key: 'account',
                hint: '12345678',
                helper: 'Encrypted. Only shown to people who owe you.',
                keyboard: TextInputType.number,
                formatters: [
                  FilteringTextInputFormatter.digitsOnly,
                  LengthLimitingTextInputFormatter(8),
                ],
              ),
            ],
            const SizedBox(height: 4),
            FilledButton(
              key: const Key('payout-save'),
              onPressed: _saving ? null : _save,
              child: const Text('Save'),
            ),
            if (widget.saved != null)
              TextButton(
                key: const Key('payout-remove'),
                onPressed: _saving ? null : _remove,
                style: TextButton.styleFrom(foregroundColor: context.sq.owe),
                child: Text('Remove ${k.label}'),
              ),
          ],
        ),
      ),
    );
  }
}
