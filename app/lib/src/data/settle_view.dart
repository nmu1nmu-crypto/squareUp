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

  /// My balance in a group in the settle currency. Null if not convertible
  /// (the UI then lists the original currencies).
  Money? myTotal(GroupSummary g) {
    final me = g.myMemberId;
    if (me == null) return Money.zero(currency);
    final c = consolidated(g.balances);
    if (c == null) return null;
    return Money(c[me] ?? 0, currency);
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

  /// Who pays whom in [g]: simplified or direct, by [simplify].
  List<(Transfer<String>, String)> transfers(GroupDetail g) {
    if (simplify) return suggestions(g.balances);
    final byCurrency = g.directDebts;
    if (byCurrency.isEmpty) return const [];
    if (!_canConvert(byCurrency.keys)) {
      return [
        for (final e in byCurrency.entries)
          for (final t in e.value) (t, e.key),
      ];
    }
    // Net each pair in the settle currency.
    final net = <(String, String), int>{};
    byCurrency.forEach((cur, list) {
      for (final t in list) {
        final m = convert(Money(t.amount, cur)).minor;
        final (a, b) = t.from.compareTo(t.to) < 0
            ? (t.from, t.to)
            : (t.to, t.from);
        final sign = a == t.from ? 1 : -1;
        net[(a, b)] = (net[(a, b)] ?? 0) + sign * m;
      }
    });
    final out = [
      for (final e in net.entries)
        if (e.value != 0)
          e.value > 0
              ? Transfer(e.key.$1, e.key.$2, e.value)
              : Transfer(e.key.$2, e.key.$1, -e.value),
    ]..sort((a, b) => b.amount.compareTo(a.amount));
    return [for (final t in out) (t, currency)];
  }
}
