import 'package:squared_core/squared_core.dart';

import 'models.dart';
import 'payout.dart';
import 'repository.dart';
import 'settle_view.dart';

/// What gets saved with a settle-up so everyone it touches can see how the
/// amount was worked out: sent to them as a phone notification and an
/// email.
///
/// Written with people's names (never "you"), because the same text goes to
/// several people. The server adds "you" for each reader.
class SettleNotice {
  SettleNotice({
    required this.from,
    required this.to,
    required this.amount,
    required this.simplified,
    required this.legs,
    this.method,
  });

  /// Who paid whom the net [amount] (in the payer's settle currency).
  final Member from;
  final Member to;
  final Money amount;
  final PaymentMethod? method;

  /// The fewest-payments plan (true) or each person-to-person debt.
  final bool simplified;

  /// One per group (more than one when settling across groups).
  final List<SettleNoticeLeg> legs;

  bool get acrossGroups => legs.length > 1;

  /// People on squareUp365 to tell, other than whoever records it: the person
  /// on the other side, plus (when simplified) anyone whose debts with
  /// these two the payment stands in for.
  Set<String> notify({required String? me}) => {
    for (final m in [...from.people, ...to.people]) ?m.userId,
    for (final l in legs) ...l.alsoAffects,
  }..remove(me);

  Map<String, Object?> toJson() => {
    'version': 1,
    'from': _person(from),
    'to': _person(to),
    'amount': _money(amount),
    'method': method?.label,
    'simplified': simplified,
    'across_groups': acrossGroups,
    'legs': [for (final l in legs) l.toJson()],
  };

  /// Builds the notice for settling [legs] (one per group). [paid] is what
  /// actually changed hands in the settle currency, which is less than the
  /// suggestion for a part payment.
  static SettleNotice build({
    required Member from,
    required Member to,
    required Money paid,
    required List<PendingPayment> legs,
    required SettleView view,
    PaymentMethod? method,
    Map<String, List<LedgerPart>>? recorded,
  }) => SettleNotice(
    from: from,
    to: to,
    amount: paid,
    method: method,
    simplified: view.simplify,
    legs: [
      for (final l in legs)
        SettleNoticeLeg.explain(
          l,
          view,
          recorded: recorded?[l.group.summary.id] ?? l.ledger,
        ),
    ],
  );
}

/// Notices name everyone, me included, so it's "Alex owes", "Sam & Jo owe".
String _owe(Member m) => m.isCouple ? 'owe' : 'owes';

/// A couple also lists its two people, so the server can say "you & Alex".
Map<String, Object?> _person(Member m) => {
  'name': m.name,
  'user_id': m.userId,
  if (m.isCouple)
    'people': [
      for (final p in m.people) {'name': p.name, 'user_id': p.userId},
    ],
};

Map<String, Object?> _money(Money m) => {
  'minor': m.minor,
  'currency': m.currency,
  'text': m.format(),
};

/// One group's part of a settle-up, with how it was worked out.
class SettleNoticeLeg {
  SettleNoticeLeg({
    required this.groupId,
    required this.groupName,
    required this.from,
    required this.to,
    required this.suggested,
    required this.recorded,
    required this.member,
    required this.how,
    this.table = const [],
    required this.plan,
    this.alsoAffects = const {},
  });

  final String groupId;
  final String groupName;
  final Member from;
  final Member to;

  /// The full suggested payment, as shown.
  final Money suggested;

  /// What was saved in the group (its own currency; less for a part
  /// payment; one row per currency when a pair owed each other in several).
  final List<LedgerPart> recorded;

  /// Members by id, to name the people in [recorded].
  final Member Function(String id) member;

  /// Plain lines explaining the amount.
  final List<String> how;

  /// The same working as a table: when simplified, one row per person
  /// (name, paid, share, settled, balance); otherwise one row per bill.
  final List<Map<String, Object?>> table;

  /// Every suggested payment in the group at the time, for context.
  final List<String> plan;

  /// Other people on squareUp365 whose debts this payment stands in for.
  final Set<String> alsoAffects;

  Map<String, Object?> toJson() => {
    'group_id': groupId,
    'group_name': groupName,
    'from': _person(from),
    'to': _person(to),
    'suggested': _money(suggested),
    'recorded': [
      for (final r in recorded)
        {
          'from': _person(member(r.from)),
          'to': _person(member(r.to)),
          ..._money(r.amount),
        },
    ],
    'how': how,
    'table': table,
    'plan': plan,
  };

  static SettleNoticeLeg explain(
    PendingPayment p,
    SettleView view, {
    required List<LedgerPart> recorded,
  }) {
    final g = p.group;
    final plan = [
      for (final s in view.payments(g))
        '${g.settleMember(s.transfer.from).name} '
            '${g.settleMember(s.transfer.from).isCouple ? 'pay' : 'pays'} '
            '${g.settleMember(s.transfer.to).name} ${_shown(s)}',
    ];
    final table = <Map<String, Object?>>[];
    final how = view.simplify
        ? _simplified(g, view, table)
        : _direct(g, p, table);
    return SettleNoticeLeg(
      groupId: g.summary.id,
      groupName: g.summary.name,
      from: p.from,
      to: p.to,
      suggested: p.amount,
      recorded: recorded,
      member: g.member,
      how: how,
      table: table,
      plan: plan,
      alsoAffects: view.simplify ? _rerouted(g, p) : const {},
    );
  }

  static String _shown(SettlePayment s) =>
      s.parts.length == 1 && s.parts.single.amount.currency == s.currency
      ? s.shown.format()
      : s.parts.length == 1
      ? '${s.parts.single.amount.format()} (≈ ${s.shown.format()})'
      : '≈ ${s.shown.format()}';

  /// Simplified: each person's paid, share and net, then the fewest
  /// payments that bring everyone to zero.
  static List<String> _simplified(
    GroupDetail g,
    SettleView view,
    List<Map<String, Object?>> table,
  ) {
    final lines = <String>[
      'squareUp365 adds up what each person paid and what their share was. '
          'Anyone who paid more than their share is owed the difference; '
          'anyone who paid less owes it. It then finds the fewest payments '
          'that bring everyone to zero, so you may pay someone you never '
          'split a bill with directly.',
    ];
    final paid = <String, Map<String, int>>{};
    final share = <String, Map<String, int>>{};
    void add(Map<String, Map<String, int>> into, String cur, String id, int v) {
      final b = into.putIfAbsent(cur, () => {});
      b[id] = (b[id] ?? 0) + v;
    }

    for (final e in g.expenses) {
      e.paidMinor.forEach((id, v) => add(paid, e.amount.currency, id, v));
      e.owedMinor.forEach((id, v) => add(share, e.amount.currency, id, v));
    }
    final settled = <String, Map<String, int>>{};
    for (final pay in g.payments) {
      add(settled, pay.amount.currency, pay.from.id, pay.amount.minor);
      add(settled, pay.amount.currency, pay.to.id, -pay.amount.minor);
    }
    for (final m in g.members) {
      String sum(Map<String, Map<String, int>> by) => _format([
        for (final e in by.entries)
          if ((e.value[m.id] ?? 0) != 0) Money(e.value[m.id]!, e.key),
      ]);
      final net = _format([
        for (final e in g.balances.entries)
          if ((e.value[m.id] ?? 0) != 0) Money(e.value[m.id]!, e.key),
      ], signed: true);
      final already = sum(settled);
      if (sum(paid) == '0' && sum(share) == '0' && already == '0') continue;
      table.add({
        'name': m.name,
        'user_id': m.userId,
        'paid': sum(paid),
        'share': sum(share),
        'settled': already == '0'
            ? ''
            : _format([
                for (final e in settled.entries)
                  if ((e.value[m.id] ?? 0) != 0) Money(e.value[m.id]!, e.key),
              ], signed: true),
        'balance': net == '0'
            ? 'square'
            : net.startsWith('-')
            ? 'owes ${net.substring(1)}'
            : 'is owed $net',
        'sign': net == '0' ? 0 : (net.startsWith('-') ? -1 : 1),
      });
      lines.add(
        '${m.name}: paid ${sum(paid)}, share ${sum(share)}'
        '${already == '0' ? '' : ', settled ${_format([for (final e in settled.entries)
                if ((e.value[m.id] ?? 0) != 0) Money(e.value[m.id]!, e.key)], signed: true)}'}'
        ' → ${net == '0'
            ? 'square'
            : net.startsWith('-')
            ? 'owes ${net.substring(1)}'
            : 'is owed $net'}',
      );
    }
    // Couples last: their two balances above, added together.
    for (final m in g.settleMembers.where((m) => m.isCouple)) {
      final net = _format([
        for (final e in g.summary.settleBalances.entries)
          if ((e.value[m.id] ?? 0) != 0) Money(e.value[m.id]!, e.key),
      ], signed: true);
      final words = net == '0'
          ? 'square'
          : net.startsWith('-')
          ? 'owe ${net.substring(1)}'
          : 'are owed $net';
      table.add({
        'name': '${m.name} together',
        'user_id': null,
        'paid': '0',
        'share': '0',
        'settled': '',
        'balance': words,
        'sign': net == '0' ? 0 : (net.startsWith('-') ? -1 : 1),
      });
      lines.add('${m.name} settle together → $words');
    }
    return lines;
  }

  /// Not simplified: the bills behind what [p.from] owes [p.to].
  static List<String> _direct(
    GroupDetail g,
    PendingPayment p,
    List<Map<String, Object?>> table,
  ) {
    final lines = <String>[
      'What ${p.from.name} ${_owe(p.from)} ${p.to.name} for each bill they shared '
          '(their share of what the other paid), less anything already '
          'paid between them.',
    ];
    final a = p.from.id;
    final b = p.to.id;
    for (final e in g.expenses) {
      if (e.paidMinor.isEmpty || e.owedMinor.isEmpty) continue;
      final d =
          directDebts(
            expenses: [
              LedgerExpense(
                currency: e.amount.currency,
                paid: g.summary.joined(e.paidMinor),
                owed: g.summary.joined(e.owedMinor),
              ),
            ],
          )[e.amount.currency] ??
          const <Transfer<String>>[];
      for (final t in d) {
        if (t.from == a && t.to == b) {
          lines.add(
            '${e.description}: ${p.from.name} ${_owe(p.from)} '
            '${Money(t.amount, e.amount.currency).format()}',
          );
          table.add({
            'bill': e.description,
            'owes': p.from.name,
            'amount': Money(t.amount, e.amount.currency).format(),
          });
        } else if (t.from == b && t.to == a) {
          lines.add(
            '${e.description}: ${p.to.name} ${_owe(p.to)} '
            '${Money(t.amount, e.amount.currency).format()}',
          );
          table.add({
            'bill': e.description,
            'owes': p.to.name,
            'amount': Money(t.amount, e.amount.currency).format(),
          });
        }
      }
    }
    for (final pay in g.payments) {
      final between = {
        g.summary.settleId(pay.from.id),
        g.summary.settleId(pay.to.id),
      };
      if (between.length == 2 && between.containsAll([a, b])) {
        lines.add(
          'Already paid: ${pay.from.name} → ${pay.to.name} '
          '${pay.amount.format()}',
        );
      }
    }
    return lines;
  }

  /// People on squareUp365 who, bill by bill, owe or are owed by the payer or
  /// payee but come out square overall, so the simplified plan has them pay
  /// nothing: this payment settles their part for them.
  static Set<String> _rerouted(GroupDetail g, PendingPayment p) {
    final square = {
      for (final m in g.settleMembers)
        if (g.summary.settleBalances.values.every((b) => (b[m.id] ?? 0) == 0))
          m.id,
    };
    final ids = <String>{};
    final pair = {p.from.id, p.to.id};
    for (final list in g.directDebts.values) {
      for (final t in list) {
        if (pair.contains(t.from) && !pair.contains(t.to)) ids.add(t.to);
        if (pair.contains(t.to) && !pair.contains(t.from)) ids.add(t.from);
      }
    }
    return {
      for (final id in ids.intersection(square))
        for (final m in g.settleMember(id).people) ?m.userId,
    };
  }

  static String _format(List<Money> amounts, {bool signed = false}) {
    if (amounts.isEmpty) return '0';
    return amounts
        .map(
          (m) => signed && m.minor < 0
              ? '-${Money(-m.minor, m.currency).format()}'
              : m.format(),
        )
        .join(' + ');
  }
}
