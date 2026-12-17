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
  });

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
}
