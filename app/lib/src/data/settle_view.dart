import 'package:squared_core/squared_core.dart';

import 'models.dart';

/// Shows money in the person's settle currency.
///
/// Original amounts are never changed; this only converts for display and for
/// "who pays whom". If a rate is missing it falls back to the original
/// currencies so nothing is ever shown wrongly.
class SettleView {
  const SettleView({
    required this.currency,
    required this.rates,
    this.sampleRates = false,
    this.simplify = true,
  });

  /// Fewest payments (true) or each person-to-person debt (false).
  final bool simplify;

  final String currency;
  final ExchangeRates? rates;

  /// Demo mode uses made-up rates; the UI says so.
  final bool sampleRates;

  bool _canConvert(Iterable<String> currencies) =>
      currencies.every((c) => c == currency) ||
      (rates != null &&
          rates!.supports(currency) &&
          currencies.every(rates!.supports));

  bool needsConversion(Iterable<String> currencies) =>
      currencies.any((c) => c != currency);

  /// Net balances converted into the settle currency, or null if a rate is
  /// missing.
  Map<String, int>? consolidated(Map<String, Map<String, int>> balances) {
    if (!_canConvert(balances.keys)) return null;
    if (rates == null) return balances[currency] ?? {};
    return rates!.consolidate(balances, currency);
  }

  /// My balance in a group in the settle currency (my partner's and mine
  /// together, if we settle as one). Null if not convertible
  /// (the UI then lists the original currencies).
  Money? myTotal(GroupSummary g) {
    final me = g.myMemberId;
    if (me == null) return Money.zero(currency);
    final c = consolidated(g.settleBalances);
    if (c == null) return null;
    return Money(c[g.settleId(me)] ?? 0, currency);
  }

  /// Suggested payments. In the settle currency when possible, otherwise one
  /// set per original currency.
  List<(Transfer<String>, String)> suggestions(
    Map<String, Map<String, int>> balances,
  ) {
    final c = consolidated(balances);
    if (c != null) {
      return [for (final t in simplifyDebts(c)) (t, currency)];
    }
    return [
      for (final e in balances.entries)
        for (final t in simplifyDebts(e.value)) (t, e.key),
    ];
  }

  Money convert(Money m) =>
      m.currency == currency || rates == null || !_canConvert([m.currency])
      ? m
      : rates!.convert(m, currency);

  /// Who pays whom in [g], as (transfer, currency shown).
  List<(Transfer<String>, String)> transfers(GroupDetail g) => [
    for (final p in payments(g)) (p.transfer, p.currency),
  ];

  /// Who pays whom in [g]: simplified or direct, by [simplify]. Each comes
  /// with the amount to record in the group's own books.
  ///
  /// A group kept in one currency is worked out and recorded in that
  /// currency and only shown converted. Recording "€46.67" rather than
  /// "£40.00" squares the group exactly for everyone, whatever currency they
  /// settle in, and stays square when rates move.
  ///
  /// A couple who settle together count as one here: [SettlePayment.transfer]
  /// has the id they share ([GroupDetail.settleMember]), while the parts to
  /// record name one of the two.
  List<SettlePayment> payments(GroupDetail g) {
    final balances = g.summary.settleBalances;
    final used = {
      for (final e in balances.entries)
        if (e.value.values.any((v) => v != 0)) e.key,
    };
    LedgerPart part(Transfer<String> t, String cur) => (
      from: g.recordId(t.from, cur, pays: true),
      to: g.recordId(t.to, cur, pays: false),
      amount: Money(t.amount, cur),
    );

    if (used.length == 1 &&
        used.single != currency &&
        _canConvert([used.single])) {
      final c = used.single;
      final list = simplify
          ? simplifyDebts(balances[c]!)
          : (g.directDebts[c] ?? const <Transfer<String>>[]);
      return [
        for (final t in list)
          SettlePayment(
            Transfer(t.from, t.to, convert(Money(t.amount, c)).minor),
            currency,
            [part(t, c)],
          ),
      ];
    }
    if (simplify) {
      return [
        for (final (t, cur) in suggestions(balances))
          SettlePayment(t, cur, [part(t, cur)]),
      ];
    }
    final byCurrency = g.directDebts;
    if (byCurrency.isEmpty) return const [];
    if (!_canConvert(byCurrency.keys)) {
      return [
        for (final e in byCurrency.entries)
          for (final t in e.value) SettlePayment(t, e.key, [part(t, e.key)]),
      ];
    }
    // Net each pair in the settle currency for showing, but save what each
    // owes in each currency, so the group squares exactly in every one.
    final net = <(String, String), int>{};
    final parts = <(String, String), List<LedgerPart>>{};
    byCurrency.forEach((cur, list) {
      for (final t in list) {
        final m = convert(Money(t.amount, cur)).minor;
        final (a, b) = t.from.compareTo(t.to) < 0
            ? (t.from, t.to)
            : (t.to, t.from);
        final sign = a == t.from ? 1 : -1;
        net[(a, b)] = (net[(a, b)] ?? 0) + sign * m;
        (parts[(a, b)] ??= []).add(part(t, cur));
      }
    });
    final out = [
      for (final e in net.entries)
        if (e.value != 0)
          SettlePayment(
            e.value >= 0
                ? Transfer(e.key.$1, e.key.$2, e.value)
                : Transfer(e.key.$2, e.key.$1, -e.value),
            currency,
            parts[e.key]!,
          ),
    ]..sort((a, b) => b.transfer.amount.compareTo(a.transfer.amount));
    return out;
  }
}

/// One payment row to save: member [from] pays member [to] [amount].
typedef LedgerPart = ({String from, String to, Money amount});

/// One suggested payment: [transfer] in [currency] is what people see;
/// [parts] are what get saved in the group: the same amount, or the amount
/// in the group's own currency, or one row per currency when a pair owes
/// each other in several.
class SettlePayment {
  const SettlePayment(this.transfer, this.currency, this.parts);
  final Transfer<String> transfer;
  final String currency;
  final List<LedgerPart> parts;

  Money get shown => Money(transfer.amount, currency);

  /// What to save when [paid] (in the shown currency) changed hands: [parts]
  /// for the full amount, or each part scaled down for a part payment.
  static List<LedgerPart> toLedger(
    Money paid,
    Money shown,
    List<LedgerPart> parts,
  ) {
    if (paid == shown || shown.minor == 0) return parts;
    if (parts.length == 1 && parts.single.amount.currency == paid.currency) {
      return [(from: parts.single.from, to: parts.single.to, amount: paid)];
    }
    return [
      for (final p in parts)
        if (_scale(p.amount.minor, paid.minor, shown.minor) case final v
            when v > 0)
          (from: p.from, to: p.to, amount: Money(v, p.amount.currency)),
    ];
  }

  static int _scale(int x, int num, int den) =>
      ((BigInt.from(x) * BigInt.from(num) * BigInt.two + BigInt.from(den)) ~/
              (BigInt.from(den) * BigInt.two))
          .toInt();
}
