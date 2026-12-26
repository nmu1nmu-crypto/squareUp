import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:share_plus/share_plus.dart';
import 'package:squared_core/squared_core.dart';
import 'package:url_launcher/url_launcher.dart';

import '../app_scope.dart';
import '../data/local_prefs.dart';
import '../data/models.dart';
import '../data/payout.dart';
import '../data/repository.dart';
import '../data/settle_view.dart';
import '../screens/get_paid_screen.dart';
import '../theme.dart';
import 'common.dart';
import 'settle_maths.dart' show coupleParts;

/// Settle up one suggested payment.
///
/// - I pay: open the payee's Monzo / PayPal / Revolut link with the amount
///   filled in, or copy their bank details. Coming back, one tap records it.
///   "Paid another way" records cash or anything else.
/// - I get paid: send a request with my link, or show it as a QR code for
///   someone at the same table. Or record that they paid me.
/// - Neither: record it.
///
/// squareUp365 never moves money: links hand off to the apps people already use.
Future<void> showSettleSheet(
  BuildContext context, {
  required String groupId,
  required Member from,
  required Member to,
  required Money amount,
  String? groupName,
  List<PendingPayment>? legs,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: context.sq.card,
    builder: (_) => SettleSheet(
      groupId: groupId,
      from: from,
      to: to,
      amount: amount,
      groupName: groupName,
      legs: legs,
    ),
  );
}

enum _Step { choose, bank, confirm, record }

class SettleSheet extends StatefulWidget {
  const SettleSheet({
    super.key,
    required this.groupId,
    required this.from,
    required this.to,
    required this.amount,
    this.groupName,
    this.legs,
  });

  final String groupId;
  final Member from;
  final Member to;
  final Money amount;
  final String? groupName;

  /// Settling across groups: the per-group payments behind [amount] (the
  /// net). Recording saves each one in its own group, in full, so every
  /// group squares up. Part payments aren't offered here.
  final List<PendingPayment>? legs;

  @override
  State<SettleSheet> createState() => _SettleSheetState();
}

class _SettleSheetState extends State<SettleSheet> {
  late Future<List<PayoutMethod>> _methods;

  /// Who I'm paying: when that's a couple, either of them can be picked, and
  /// it counts for both.
  late Member _payee = widget.to.people.first;
  late _Step _step = (widget.from.isMe || widget.to.isMe)
      ? _Step.choose
      : _Step.record;

  /// The method used on the confirm step.
  PayoutMethod? _used;
  bool _showQr = false;

  /// Which of my ways to get paid a request sends, when I have more than
  /// one. Starts with the one picked last time.
  PayoutKind? _requestKind;
  bool _saving = false;
  bool _loaded = false;

  bool get _iPay => widget.from.isMe;
  bool get _iGetPaid => widget.to.isMe;

  /// Who did it, for "You paid £20.00".
  String _name(Member m) => m.isMe ? 'You' : m.name;
  String get _reference => widget.groupName == null || _combined
      ? 'squareUp365'
      : 'squareUp365 ${widget.groupName}';

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_loaded) return;
    _loaded = true;
    final repo = AppScope.of(context).repository;
    // Whose details matter: the payee's when I pay, mine when I get paid.
    if (_iGetPaid) {
      LocalPrefs.lastRequestKind().then((k) {
        final kind = PayoutKind.parse(k);
        if (mounted && kind != null && _requestKind == null) {
          setState(() => _requestKind = kind);
        }
      });
    }
    _methods = _iGetPaid
        ? repo.loadMyPayoutMethods()
        : _iPay
        ? _firstPayee()
        : Future.value(const []);
  }

  Future<List<PayoutMethod>> _methodsOf(Member m) => m.userId == null
      ? Future.value(const [])
      : AppScope.of(context).repository.loadPayoutMethods(m.userId!);

  /// Starts a couple on whichever of them has added a way to get paid.
  Future<List<PayoutMethod>> _firstPayee() async {
    final people = widget.to.people;
    final all = await Future.wait([for (final m in people) _methodsOf(m)]);
    final i = all.indexWhere((l) => l.isNotEmpty);
    if (i > 0 && mounted) setState(() => _payee = people[i]);
    return all[i < 0 ? 0 : i];
  }

  void _pickPayee(Member m) => setState(() {
    _payee = m;
    _methods = _methodsOf(m);
  });

  /// [parts] saved under the person I paid, when the payee is a couple.
  List<LedgerPart> _toPayee(PendingPayment l, List<LedgerPart> parts) {
    if (!_iPay || !widget.to.isCouple || !l.to.isCouple) return parts;
    final paid = l.to.people.firstWhere(
      (m) => m.userId == null ? m.id == _payee.id : m.userId == _payee.userId,
      orElse: () => l.to.people.first,
    );
    return [
      for (final p in parts) (from: p.from, to: paid.id, amount: p.amount),
    ];
  }

  void _toast(String message) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));

  Future<void> _copy(String value, String what) async {
    await Clipboard.setData(ClipboardData(text: value));
    if (mounted) _toast('$what copied');
  }

  Future<void> _pay(PayoutMethod m) async {
    if (m.kind == PayoutKind.bank) {
      setState(() => _step = _Step.bank);
      return;
    }
    final link = m.link(widget.amount, reference: _reference);
    if (link == null) return;
    if (!m.fillsAmount(widget.amount)) {
      // Revolut (and Monzo outside GBP) can't take the amount in the link,
      // so have it ready to paste.
      await Clipboard.setData(
        ClipboardData(text: PayoutMethod.plainAmount(widget.amount)),
      );
    }
    final opened = await launchUrl(link, mode: LaunchMode.externalApplication);
    if (!mounted) return;
    if (!opened) {
      _toast("Couldn't open ${m.kind.label}");
      return;
    }
    // Waiting here when they come back from the other app.
    setState(() {
      _used = m;
      _step = _Step.confirm;
    });
  }

  bool get _combined => (widget.legs?.length ?? 0) > 1;

  Future<void> _record(Money amount, PaymentMethod? method) async {
    setState(() => _saving = true);
    final repo = AppScope.of(context).repository;
    try {
      final view = await repo.loadSettleView();
      final List<PendingPayment> legs;
      if (_combined) {
        legs = widget.legs!;
      } else {
        // The suggestion as it stands now, for the amount to save in the
        // group's own currency and for the breakdown people are sent.
        final g = await repo.loadGroup(widget.groupId);
        legs = [
          PendingPayment.inGroup(g, view).firstWhere(
            (p) => p.from.id == widget.from.id && p.to.id == widget.to.id,
            orElse: () => PendingPayment(g, widget.from, widget.to, amount),
          ),
        ];
      }
      // Across groups: one payment per group, each in full, so every group
      // squares up although only the net changed hands. One group: what was
      // paid, in the group's own currency.
      final recorded = {
        for (final l in legs)
          l.group.summary.id: _toPayee(
            l,
            _combined
                ? l.ledger
                : SettlePayment.toLedger(amount, l.amount, l.ledger),
          ),
      };
      await repo.recordSettlement(
        payments: [
          for (final l in legs)
            for (final p in recorded[l.group.summary.id]!)
              (
                groupId: l.group.summary.id,
                fromMemberId: p.from,
                toMemberId: p.to,
                amount: p.amount,
              ),
        ],
        notice: SettleNotice.build(
          from: widget.from,
          to: widget.to,
          paid: amount,
          legs: legs,
          view: view,
          method: method,
          recorded: recorded,
        ),
        method: method,
      );
      if (!mounted) return;
      Navigator.pop(context);
      _toast(
        _combined && amount.minor == 0
            ? 'Recorded: ${_us.youName} and $_otherName are square in '
                  '${widget.legs!.length} groups'
            : _combined
            ? 'Recorded: ${_name(widget.from)} paid ${amount.format()}, '
                  'squaring ${widget.legs!.length} groups'
            : 'Recorded: ${_name(widget.from)} paid ${amount.format()}'
                  '${method == null ? '' : ' by ${method.label.toLowerCase()}'}',
      );
    } catch (e) {
      if (mounted) {
        setState(() => _saving = false);
        _toast('Could not record the payment. Try again.');
      }
    }
  }

  Member get _us => widget.from.isMe ? widget.from : widget.to;
  String get _otherName => widget.from.isMe ? widget.to.name : widget.from.name;

  Future<void> _request(PayoutMethod? m) async {
    final link = m?.link(widget.amount, reference: _reference);
    final where = widget.groupName == null ? '' : ' for ${widget.groupName}';
    final how = link != null
        ? 'You can pay here: $link'
        : m?.kind == PayoutKind.bank
        ? 'Bank transfer to ${m!.accountName}, sort code '
              '${m.sortCodeDisplay}, account ${m.accountNumber}.'
        : '';
    await SharePlus.instance.share(
      ShareParams(
        text:
            'Hi ${widget.from.name}, squaring up$where: '
                    '${widget.amount.format()}. $how'
                .trim(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.viewInsetsOf(context).bottom;
    return SafeArea(
      child: AnimatedSize(
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOut,
        alignment: Alignment.topCenter,
        child: Padding(
          padding: EdgeInsets.fromLTRB(20, 0, 20, 16 + bottom),
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                _Header(
                  from: widget.from,
                  to: widget.to,
                  amount: widget.amount,
                  groupName: widget.groupName,
                ),
                if (_combined) ...[
                  const SizedBox(height: 14),
                  _Legs(widget.legs!),
                ],
                if (!_combined &&
                    (widget.from.isCouple || widget.to.isCouple)) ...[
                  const SizedBox(height: 14),
                  _CoupleNote(groupId: widget.groupId, sheet: widget),
                ],
                const SizedBox(height: 20),
                if (_combined && widget.amount.minor == 0)
                  _evenStep()
                else
                  switch (_step) {
                    _Step.choose => _chooser(),
                    _Step.bank => _bankStep(),
                    _Step.confirm => _confirmStep(),
                    _Step.record => _RecordForm(
                      amount: widget.amount,
                      received: _iGetPaid,
                      saving: _saving,
                      fixedAmount: _combined,
                      onBack: (widget.from.isMe || widget.to.isMe)
                          ? () => setState(() => _step = _Step.choose)
                          : null,
                      onRecord: _record,
                    ),
                  },
              ],
            ),
          ),
        ),
      ),
    );
  }

  // -------------------------------------------------------------------- even

  /// Across groups the two cancel out: nothing to pay, just square up.
  Widget _evenStep() {
    final text = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'What you owe $_otherName and what $_otherName '
          '${widget.from.isMe ? widget.to.owes : widget.from.owes} you cancel '
          'out. Nobody needs to pay.',
          textAlign: TextAlign.center,
          style: text.bodyMedium?.copyWith(color: context.sq.mutedInk),
        ),
        const SizedBox(height: 16),
        FilledButton(
          key: const Key('settle-even'),
          onPressed: _saving
              ? null
              : () => _record(widget.amount, PaymentMethod.other),
          child: _saving
              ? const _Spinner()
              : Text('Square up ${widget.legs!.length} groups'),
        ),
      ],
    );
  }

  // ------------------------------------------------------------------ choose

  Widget _chooser() => FutureBuilder<List<PayoutMethod>>(
    future: _methods,
    builder: (context, snap) {
      if (!snap.hasData) {
        return const SizedBox(
          height: 120,
          child: Center(child: CircularProgressIndicator()),
        );
      }
      return _iPay ? _payChooser(snap.data!) : _requestChooser(snap.data!);
    },
  );

  Widget _payChooser(List<PayoutMethod> raw) {
    if (!widget.to.isCouple) return _payOptions(raw);
    final text = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Pay either of them', style: text.titleSmall),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          children: [
            for (final m in widget.to.people)
              ChoiceChip(
                key: Key('payee-${m.id}'),
                showCheckmark: false,
                label: Text(m.name),
                selected: m.id == _payee.id,
                onSelected: (_) => _pickPayee(m),
              ),
          ],
        ),
        const SizedBox(height: 14),
        _payOptions(raw),
      ],
    );
  }

  Widget _payOptions(List<PayoutMethod> raw) {
    final text = Theme.of(context).textTheme;
    final muted = context.sq.mutedInk;
    final methods = sortForPaying(raw, widget.amount);
    final payee = _payee.name;
    final other = TextButton(
      key: const Key('settle-other-way'),
      onPressed: () => setState(() => _step = _Step.record),
      child: const Text('Paid another way? Record cash or other'),
    );

    if (methods.isEmpty) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            "$payee hasn't added a way to get paid yet. Pay them however "
            'you usually do, then record it here.',
            style: text.bodyMedium?.copyWith(color: muted),
          ),
          const SizedBox(height: 16),
          FilledButton(
            key: const Key('settle-record'),
            onPressed: () => setState(() => _step = _Step.record),
            child: Text('Record ${widget.amount.format()} payment'),
          ),
          const SizedBox(height: 4),
          TextButton.icon(
            key: const Key('settle-ask-details'),
            onPressed: () => SharePlus.instance.share(
              ShareParams(
                text:
                    'Hi $payee, I owe you ${widget.amount.format()} on '
                    'squareUp365. Add your Monzo, PayPal, Revolut or bank '
                    'details under Profile > Get paid and I can pay you in '
                    'a tap.',
              ),
            ),
            icon: const Icon(Icons.ios_share_rounded, size: 18),
            label: Text('Ask $payee for their details'),
          ),
        ],
      );
    }

    final first = methods.first;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FilledButton.icon(
          key: const Key('settle-pay-primary'),
          onPressed: () => _pay(first),
          icon: Icon(payoutIcon(first.kind), size: 20),
          label: Text(
            first.kind == PayoutKind.bank
                ? 'Pay by bank transfer'
                : 'Pay with ${first.kind.label}',
          ),
        ),
        const SizedBox(height: 6),
        Text(
          _hint(first),
          textAlign: TextAlign.center,
          style: text.bodySmall?.copyWith(color: muted),
        ),
        if (methods.length > 1) ...[
          const SizedBox(height: 18),
          Text('Other ways to pay $payee', style: text.titleSmall),
          const SizedBox(height: 4),
          for (final m in methods.skip(1))
            _MethodTile(
              key: Key('settle-method-${m.kind.name}'),
              icon: payoutIcon(m.kind),
              title: m.kind.label,
              subtitle: _hint(m),
              trailing: m.kind == PayoutKind.bank
                  ? Icons.chevron_right_rounded
                  : Icons.open_in_new_rounded,
              onTap: () => _pay(m),
            ),
        ],
        const SizedBox(height: 10),
        const Divider(height: 1),
        const SizedBox(height: 6),
        other,
      ],
    );
  }

  String _hint(PayoutMethod m) => switch (m.kind) {
    PayoutKind.bank => 'Copy ${_payee.name}\'s sort code and account number',
    _ when m.fillsAmount(widget.amount) =>
      'Opens ${m.summary} with ${widget.amount.format()} filled in',
    _ => 'Opens ${m.summary}. We copy ${widget.amount.format()} to paste',
  };

  Widget _requestChooser(List<PayoutMethod> mine) {
    final text = Theme.of(context).textTheme;
    final muted = context.sq.mutedInk;
    final payer = widget.from.name;
    // Best first: links that carry the amount, then other links, then bank.
    final options = sortForPaying(mine, widget.amount);
    final primary =
        options.where((m) => m.kind == _requestKind).firstOrNull ??
        options.firstOrNull;
    final linkMethod = primary?.kind == PayoutKind.bank ? null : primary;
    final record = TextButton(
      key: const Key('settle-mark-received'),
      onPressed: () => setState(() => _step = _Step.record),
      child: Text(
        widget.from.isCouple
            ? 'Already paid? Record it'
            : '$payer already paid? Record it',
      ),
    );

    if (mine.isEmpty) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Add your Monzo, PayPal, Revolut or bank details so $payer can '
            'pay you in a tap. Only people in your groups see them.',
            style: text.bodyMedium?.copyWith(color: muted),
          ),
          const SizedBox(height: 16),
          FilledButton.icon(
            key: const Key('settle-add-get-paid'),
            onPressed: () {
              Navigator.pop(context);
              context.push('/get-paid');
            },
            icon: const Icon(Icons.add_rounded, size: 20),
            label: const Text('Add how you get paid'),
          ),
          const SizedBox(height: 4),
          record,
        ],
      );
    }

    final link = linkMethod?.link(widget.amount, reference: _reference);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Only worth a choice when there is more than one way.
        if (options.length > 1) ...[
          Text('Get paid with', style: text.titleSmall),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final m in options)
                ChoiceChip(
                  key: Key('request-with-${m.kind.name}'),
                  avatar: Icon(payoutIcon(m.kind), size: 18),
                  showCheckmark: false,
                  label: Text(
                    m.kind == PayoutKind.bank ? 'Bank' : m.kind.label,
                  ),
                  selected: m.kind == primary?.kind,
                  onSelected: (_) {
                    setState(() => _requestKind = m.kind);
                    LocalPrefs.setLastRequestKind(m.kind.name);
                  },
                ),
            ],
          ),
          const SizedBox(height: 14),
        ],
        FilledButton.icon(
          key: const Key('settle-request'),
          onPressed: () => _request(primary),
          icon: const Icon(Icons.ios_share_rounded, size: 20),
          label: Text('Request ${widget.amount.format()}'),
        ),
        const SizedBox(height: 6),
        Text(
          linkMethod == null
              ? 'Sends $payer your bank details'
              : linkMethod.fillsAmount(widget.amount)
              ? 'Sends $payer your ${linkMethod.summary} link with '
                    '${widget.amount.format()} filled in'
              : 'Sends $payer your ${linkMethod.summary} link. '
                    '${linkMethod.kind.label} links can\'t include the '
                    'amount, so the message says it.',
          textAlign: TextAlign.center,
          style: text.bodySmall?.copyWith(color: muted),
        ),
        if (link != null) ...[
          const SizedBox(height: 10),
          OutlinedButton.icon(
            key: const Key('settle-show-qr'),
            onPressed: () => setState(() => _showQr = !_showQr),
            icon: Icon(
              _showQr ? Icons.expand_less_rounded : Icons.qr_code_2_rounded,
              size: 20,
            ),
            label: Text(
              _showQr
                  ? 'Hide QR code'
                  : options.length > 1
                  ? 'Show ${linkMethod!.kind.label} QR code'
                  : 'Show QR code to scan',
            ),
          ),
          if (_showQr) ...[
            const SizedBox(height: 14),
            Center(
              child: Container(
                key: const Key('settle-qr'),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: context.sq.line),
                ),
                child: QrImageView(
                  data: link.toString(),
                  size: 188,
                  backgroundColor: Colors.white,
                ),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              '$payer scans this with their camera to pay you',
              textAlign: TextAlign.center,
              style: text.bodySmall?.copyWith(color: muted),
            ),
            // What the code opens, so nobody scans blind.
            Text(
              '${link.host}${link.path}',
              key: const Key('settle-qr-link'),
              textAlign: TextAlign.center,
              style: text.bodySmall?.copyWith(
                color: context.sq.ink,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ],
        const SizedBox(height: 10),
        const Divider(height: 1),
        const SizedBox(height: 6),
        record,
      ],
    );
  }

  // -------------------------------------------------------------------- bank

  Widget _bankStep() => FutureBuilder<List<PayoutMethod>>(
    future: _methods,
    builder: (context, snap) {
      final bank = snap.data?.where((m) => m.kind == PayoutKind.bank).first;
      if (bank == null) return const SizedBox.shrink();
      final text = Theme.of(context).textTheme;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Copy each detail into your banking app.',
            style: text.bodyMedium?.copyWith(color: context.sq.mutedInk),
          ),
          const SizedBox(height: 10),
          DecoratedBox(
            decoration: BoxDecoration(
              border: Border.all(color: context.sq.line),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Column(
              children: [
                _CopyRow('Name', bank.accountName!, onCopy: _copy),
                const Divider(height: 1, indent: 16),
                _CopyRow(
                  'Sort code',
                  bank.sortCodeDisplay,
                  copyValue: bank.sortCode,
                  onCopy: _copy,
                ),
                const Divider(height: 1, indent: 16),
                _CopyRow('Account number', bank.accountNumber!, onCopy: _copy),
                const Divider(height: 1, indent: 16),
                _CopyRow(
                  'Amount',
                  widget.amount.format(),
                  copyValue: PayoutMethod.plainAmount(widget.amount),
                  onCopy: _copy,
                ),
                const Divider(height: 1, indent: 16),
                _CopyRow('Reference', _reference, onCopy: _copy),
              ],
            ),
          ),
          const SizedBox(height: 16),
          FilledButton(
            key: const Key('settle-bank-sent'),
            onPressed: _saving
                ? null
                : () => _record(widget.amount, PaymentMethod.bank),
            child: _saving
                ? const _Spinner()
                : Text("I've sent ${widget.amount.format()}"),
          ),
          TextButton(
            onPressed: () => setState(() => _step = _Step.choose),
            child: const Text('Back'),
          ),
        ],
      );
    },
  );

  // ----------------------------------------------------------------- confirm

  Widget _confirmStep() {
    final m = _used!;
    final text = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Did you pay ${_payee.name} ${widget.amount.format()} '
          'with ${m.kind.label}?',
          style: text.titleMedium,
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 6),
        Text(
          "We can't see your ${m.kind.label} account, so let us know and "
          "we'll square up the group.",
          textAlign: TextAlign.center,
          style: text.bodySmall?.copyWith(color: context.sq.mutedInk),
        ),
        const SizedBox(height: 16),
        FilledButton(
          key: const Key('settle-confirm-paid'),
          onPressed: _saving
              ? null
              : () => _record(widget.amount, PaymentMethod.fromPayout(m.kind)),
          child: _saving ? const _Spinner() : const Text('Yes, I paid'),
        ),
        const SizedBox(height: 4),
        TextButton(
          key: const Key('settle-not-yet'),
          onPressed: () => setState(() => _step = _Step.choose),
          child: const Text('Not yet'),
        ),
      ],
    );
  }
}

/// "You → Priya", the amount, and the group.
class _Header extends StatelessWidget {
  const _Header({
    required this.from,
    required this.to,
    required this.amount,
    this.groupName,
  });
  final Member from;
  final Member to;
  final Money amount;
  final String? groupName;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Column(
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            MemberAvatar(from, radius: 22, ring: true),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: Icon(
                Icons.arrow_forward_rounded,
                color: context.sq.mutedInk,
                size: 20,
              ),
            ),
            MemberAvatar(to, radius: 22, ring: true),
          ],
        ),
        const SizedBox(height: 12),
        Text(
          '${from.youName} ${from.owes} ${to.youName}',
          style: text.titleMedium,
        ),
        const SizedBox(height: 2),
        Text(
          amount.format(),
          key: const Key('settle-amount'),
          style: text.headlineLarge?.copyWith(
            fontWeight: FontWeight.w800,
            color: from.isMe ? context.sq.owe : context.sq.greenDark,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
        if (groupName != null)
          Text(
            groupName!,
            style: text.bodySmall?.copyWith(color: context.sq.mutedInk),
          ),
      ],
    );
  }
}

class _MethodTile extends StatelessWidget {
  const _MethodTile({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.trailing,
    required this.onTap,
  });
  final IconData icon;
  final String title;
  final String subtitle;
  final IconData trailing;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => ListTile(
    contentPadding: EdgeInsets.zero,
    minTileHeight: 56,
    leading: Container(
      width: 40,
      height: 40,
      decoration: BoxDecoration(
        color: context.sq.mint,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Icon(icon, size: 20, color: context.sq.greenDark),
    ),
    title: Text(title),
    subtitle: Text(subtitle),
    trailing: Icon(trailing, size: 20, color: context.sq.mutedInk),
    onTap: onTap,
  );
}

class _CopyRow extends StatelessWidget {
  const _CopyRow(
    this.label,
    this.value, {
    this.copyValue,
    required this.onCopy,
  });
  final String label;
  final String value;
  final String? copyValue;
  final Future<void> Function(String value, String what) onCopy;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return InkWell(
      onTap: () => onCopy(copyValue ?? value, label),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 8, 10),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    style: text.bodySmall?.copyWith(color: context.sq.mutedInk),
                  ),
                  Text(
                    value,
                    style: text.titleMedium?.copyWith(
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
            ),
            IconButton(
              tooltip: 'Copy $label',
              onPressed: () => onCopy(copyValue ?? value, label),
              icon: Icon(
                Icons.copy_rounded,
                size: 20,
                color: context.sq.greenDark,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Cash, bank transfer or other, with the amount editable for part
/// payments.
/// The per-group payments behind a payment settled across groups:
/// "Christmas Meal   Sue owes you £50.00".
class _Legs extends StatelessWidget {
  const _Legs(this.legs);
  final List<PendingPayment> legs;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final sq = context.sq;
    return DecoratedBox(
      key: const Key('settle-legs'),
      decoration: BoxDecoration(
        border: Border.all(color: sq.line),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        child: Column(
          children: [
            for (final l in legs)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        l.group.summary.name,
                        overflow: TextOverflow.ellipsis,
                        style: text.bodyMedium,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Text(
                      l.from.isMe
                          ? 'You owe ${l.amount.format()}'
                          : '${l.from.isCouple ? 'Owe' : 'Owes'} you '
                                '${l.amount.format()}',
                      style: text.bodyMedium?.copyWith(
                        color: l.from.isMe ? sq.owe : sq.greenDark,
                        fontWeight: FontWeight.w600,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
              ),
            Divider(height: 8, color: sq.line),
            Padding(
              padding: const EdgeInsets.only(top: 4, bottom: 6),
              child: Text(
                'Recording it squares each group, so only the difference '
                'is paid.',
                style: text.bodySmall?.copyWith(color: sq.mutedInk),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Why a couple's amount isn't what either of them owes: each one's balance,
/// and that one payment counts for both.
class _CoupleNote extends StatefulWidget {
  const _CoupleNote({required this.groupId, required this.sheet});
  final String groupId;
  final SettleSheet sheet;

  @override
  State<_CoupleNote> createState() => _CoupleNoteState();
}

class _CoupleNoteState extends State<_CoupleNote> {
  Future<(GroupDetail, SettleView)>? _data;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final repo = AppScope.of(context).repository;
    _data ??= (repo.loadGroup(widget.groupId), repo.loadSettleView()).wait;
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final sq = context.sq;
    final couples = [
      for (final m in [widget.sheet.from, widget.sheet.to])
        if (m.isCouple) m,
    ];
    return FutureBuilder(
      future: _data,
      builder: (context, snap) => Container(
        key: const Key('settle-couple-note'),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          border: Border.all(color: sq.line),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final c in couples) ...[
              Text('${c.youName} settle together', style: text.titleSmall),
              if (snap.data case (final group, final view))
                Text(
                  '${coupleParts(group, c, view)} in this group',
                  key: Key('settle-couple-parts-${c.id}'),
                  style: text.bodyMedium?.copyWith(color: sq.mutedInk),
                ),
              const SizedBox(height: 4),
            ],
            Text(
              widget.sheet.from.isCouple
                  ? 'Either of ${widget.sheet.from.isMe ? 'you' : 'them'} can '
                        'pay, and it counts for both.'
                  : 'One payment to either of '
                        '${widget.sheet.to.isMe ? 'you' : 'them'} counts for '
                        'both.',
              style: text.bodySmall?.copyWith(color: sq.mutedInk),
            ),
          ],
        ),
      ),
    );
  }
}

class _RecordForm extends StatefulWidget {
  const _RecordForm({
    required this.amount,
    required this.received,
    required this.saving,
    required this.onRecord,
    this.onBack,
    this.fixedAmount = false,
  });
  final Money amount;
  final bool received;
  final bool saving;

  /// Settling across groups: the amount can't be changed.
  final bool fixedAmount;
  final VoidCallback? onBack;
  final Future<void> Function(Money amount, PaymentMethod method) onRecord;

  @override
  State<_RecordForm> createState() => _RecordFormState();
}

class _RecordFormState extends State<_RecordForm> {
  late final _amount = TextEditingController(
    text: widget.amount.abs().toDecimalString(),
  );
  PaymentMethod _method = PaymentMethod.cash;
  String? _error;

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  Money? get _parsed {
    try {
      final m = Money.parse(_amount.text, widget.amount.currency);
      return m.minor > 0 ? m : null;
    } on FormatException {
      return null;
    }
  }

  void _submit() {
    final m = _parsed;
    if (m == null) {
      setState(() => _error = 'Enter an amount above zero');
      return;
    }
    widget.onRecord(m, _method);
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final value = _parsed;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('How was it paid?', style: text.titleSmall),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          children: [
            for (final m in const [
              PaymentMethod.cash,
              PaymentMethod.bank,
              PaymentMethod.other,
            ])
              ChoiceChip(
                key: Key('record-method-${m.name}'),
                label: Text(m.label),
                selected: _method == m,
                onSelected: (_) => setState(() => _method = m),
              ),
          ],
        ),
        const SizedBox(height: 16),
        Text('Amount', style: text.titleSmall),
        const SizedBox(height: 6),
        TextField(
          key: const Key('record-amount'),
          controller: _amount,
          readOnly: widget.fixedAmount,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: requiredDecoration(
            context,
            InputDecoration(
              prefixText: _symbol(widget.amount.currency),
              helperText:
                  value != null && value.minor < widget.amount.abs().minor
                  ? 'Part payment. The rest stays owed.'
                  : ' ',
              errorText: _error,
            ),
            missing: _amount.text.trim().isEmpty,
          ),
          onChanged: (_) => setState(() => _error = null),
        ),
        const SizedBox(height: 12),
        FilledButton(
          key: const Key('record-submit'),
          onPressed: widget.saving ? null : _submit,
          child: widget.saving
              ? const _Spinner()
              : Text(
                  value == null
                      ? 'Record payment'
                      : widget.received
                      ? 'Record ${value.format()} received'
                      : 'Record ${value.format()} paid',
                ),
        ),
        if (widget.onBack != null)
          TextButton(onPressed: widget.onBack, child: const Text('Back')),
      ],
    );
  }
}

/// "£" for GBP, "CHF " where there is no symbol.
String _symbol(String currency) {
  final s = Money(0, currency).format().replaceAll(RegExp(r'[\d.,\s]'), '');
  return s.length > 1 ? '$s ' : s;
}

class _Spinner extends StatelessWidget {
  const _Spinner();

  @override
  Widget build(BuildContext context) => const SizedBox.square(
    dimension: 20,
    child: CircularProgressIndicator(strokeWidth: 2.4),
  );
}
