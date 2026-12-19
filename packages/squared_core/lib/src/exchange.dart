import 'currency.dart';
import 'money.dart';

/// A day's exchange rates, all quoted against one base currency
/// ("1 base = rate units of X").
///
/// Rates are held as exact fractions (scaled integers) so converting is
/// deterministic. Original amounts are never changed: conversion is only used
/// for display totals and settle-up suggestions.
class ExchangeRates {
  /// [perBase] maps currency code to how many units of it one [base] buys.
  ExchangeRates({
    required String base,
    required Map<String, num> perBase,
    this.asOf,
  }) : base = normaliseCurrency(base),
       _rates = {
         for (final e in perBase.entries)
           normaliseCurrency(e.key): _toScaled(e.value),
       } {
    _rates[this.base] = _scale;
  }

  final String base;
  final DateTime? asOf;
  final Map<String, BigInt> _rates;

  // Rates are stored multiplied by 10^12 (enough for e.g. 1 USD = 25,000 VND
  // or 1 KWD = 3.25 USD without losing precision).
  static final BigInt _scale = BigInt.from(10).pow(12);

  static BigInt _toScaled(num rate) {
    if (rate <= 0 || rate.isNaN || rate.isInfinite) {
      throw ArgumentError.value(rate, 'rate', 'Rates must be positive');
    }
    // Go through a decimal string so 0.1 becomes exactly 1/10.
    final s = rate.toStringAsFixed(12);
    final parts = s.split('.');
    return BigInt.parse(parts[0] + parts[1].padRight(12, '0').substring(0, 12));
  }

  Set<String> get currencies => _rates.keys.toSet();

  bool supports(String currency) =>
      _rates.containsKey(normaliseCurrency(currency));

  /// Exact conversion factor from one minor unit of [from] to minor units of
  /// [to], as a numerator/denominator pair.
  (BigInt, BigInt) _factor(String from, String to) {
    final f = normaliseCurrency(from);
    final t = normaliseCurrency(to);
    final rf = _rates[f];
    final rt = _rates[t];
    if (rf == null || rt == null) {
      throw StateError('No exchange rate for ${rf == null ? f : t}');
    }
    final ef = currencyExponent(f);
    final et = currencyExponent(t);
    // minor_to = minor_from / 10^ef / rf * rt * 10^et
    var num = rt;
    var den = rf;
    if (et >= ef) {
      num *= BigInt.from(10).pow(et - ef);
    } else {
      den *= BigInt.from(10).pow(ef - et);
    }
    return (num, den);
  }

  /// Converts one amount, rounding half away from zero.
  Money convert(Money amount, String to) {
    if (amount.currency == normaliseCurrency(to)) return amount;
    final (n, d) = _factor(amount.currency, to);
    final x = BigInt.from(amount.minor) * n;
    final q = _roundHalfAway(x, d);
    return Money(q.toInt(), to);
  }

  /// Converts a set of balances that sum to zero so the result still sums to
  /// exactly zero (largest remainder rounding; ties go to the first listed).
  Map<K, int> convertBalances<K>(Map<K, int> balances, String from, String to) {
    if (normaliseCurrency(from) == normaliseCurrency(to)) {
      return Map<K, int>.of(balances);
    }
    final (n, d) = _factor(from, to);
    final keys = balances.keys.toList();
    final floors = <K, BigInt>{};
    final remainders = <K, BigInt>{};
    var sum = BigInt.zero;
    for (final k in keys) {
      final x = BigInt.from(balances[k]!) * n;
      // Floor division that works for negatives.
      var q = x ~/ d;
      if (x.isNegative && q * d != x) q -= BigInt.one;
      floors[k] = q;
      remainders[k] = x - q * d;
      sum += q;
    }
    // Exact total (zero for real balances); hand out the missing units.
    final exactTotal = _roundHalfAway(
      balances.values.fold<BigInt>(BigInt.zero, (a, b) => a + BigInt.from(b)) *
          n,
      d,
    );
    var leftover = (exactTotal - sum).toInt();
    final order = List<int>.generate(keys.length, (i) => i)
      ..sort((a, b) {
        final c = remainders[keys[b]]!.compareTo(remainders[keys[a]]!);
        return c != 0 ? c : a.compareTo(b);
      });
    final result = {for (final k in keys) k: floors[k]!.toInt()};
    for (final i in order) {
      if (leftover <= 0) break;
      result[keys[i]] = result[keys[i]]! + 1;
      leftover--;
    }
    return result;
  }

  /// Folds per-currency balances (as from computeBalances) into a single
  /// currency. Each currency's balances are converted with
  /// [convertBalances], so the result still sums to zero.
  Map<K, int> consolidate<K>(Map<String, Map<K, int>> perCurrency, String to) {
    final out = <K, int>{};
    for (final e in perCurrency.entries) {
      convertBalances(e.value, e.key, to).forEach((k, v) {
        out[k] = (out[k] ?? 0) + v;
      });
    }
    return out;
  }

  static BigInt _roundHalfAway(BigInt x, BigInt d) {
    final neg = x.isNegative;
    final a = x.abs();
    var q = a ~/ d;
    if ((a - q * d) * BigInt.two >= d) q += BigInt.one;
    return neg ? -q : q;
  }
}
