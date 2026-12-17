import 'currency.dart';

/// An amount of money in a single currency, stored as integer minor units.
///
/// `Money(1250, 'GBP')` is £12.50. Doubles are never used for money because
/// they cannot represent most decimal amounts exactly.
class Money implements Comparable<Money> {
  /// Creates an amount of [minor] units of [currency].
  Money(this.minor, String currency) : currency = normaliseCurrency(currency);

  /// Zero in [currency].
  Money.zero(String currency) : this(0, currency);

  /// Parses a user-typed amount such as `"12.5"`, `"12.50"` or `"1,234.56"`.
  ///
  /// Throws [FormatException] for anything that is not a plain decimal number
  /// or that has more decimal places than the currency allows.
  factory Money.parse(String input, String currency) {
    final exp = currencyExponent(currency);
    var text = input.trim().replaceAll(',', '').replaceAll(' ', '');
    var negative = false;
    if (text.startsWith('-')) {
      negative = true;
      text = text.substring(1);
    }
    final match = RegExp(r'^(\d*)(?:\.(\d*))?$').firstMatch(text);
    if (text.isEmpty || match == null || text == '.') {
      throw FormatException('Not an amount', input);
    }
    final whole = match.group(1)!.isEmpty ? '0' : match.group(1)!;
    final frac = match.group(2) ?? '';
    if (frac.length > exp) {
      throw FormatException(
        'Too many decimal places for $currency (max $exp)',
        input,
      );
    }
    final minor =
        int.parse(whole) * _pow10(exp) +
        (frac.isEmpty ? 0 : int.parse(frac.padRight(exp, '0')));
    return Money(negative ? -minor : minor, currency);
  }

  /// Amount in minor units (pence for GBP).
  final int minor;

  /// ISO 4217 code, upper case.
  final String currency;

  bool get isZero => minor == 0;
  bool get isNegative => minor < 0;
  bool get isPositive => minor > 0;

  Money operator +(Money other) {
    _sameCurrency(other);
    return Money(minor + other.minor, currency);
  }

  Money operator -(Money other) {
    _sameCurrency(other);
    return Money(minor - other.minor, currency);
  }

  Money operator -() => Money(-minor, currency);

  Money abs() => minor < 0 ? -this : this;

  /// Plain decimal string with no symbol, e.g. `"12.50"` or `"-3.00"`.
  String toDecimalString() {
    final exp = currencyExponent(currency);
    final sign = minor < 0 ? '-' : '';
    final a = minor.abs();
    if (exp == 0) return '$sign$a';
    final p = _pow10(exp);
    final whole = a ~/ p;
    final frac = (a % p).toString().padLeft(exp, '0');
    return '$sign$whole.$frac';
  }

  /// Human-friendly string with symbol and thousands separators,
  /// e.g. `"£1,234.50"` or `"-£3.00"`.
  String format() {
    final dec = abs().toDecimalString();
    final parts = dec.split('.');
    final grouped = parts[0].replaceAllMapped(
      RegExp(r'(\d)(?=(\d{3})+$)'),
      (m) => '${m[1]},',
    );
    final body = parts.length > 1 ? '$grouped.${parts[1]}' : grouped;
    return '${minor < 0 ? '-' : ''}${currencySymbol(currency)}$body';
  }

  void _sameCurrency(Money other) {
    if (other.currency != currency) {
      throw ArgumentError(
        'Cannot combine $currency with ${other.currency}. '
        'Balances are kept per currency.',
      );
    }
  }

  @override
  int compareTo(Money other) {
    _sameCurrency(other);
    return minor.compareTo(other.minor);
  }

  @override
  bool operator ==(Object other) =>
      other is Money && other.minor == minor && other.currency == currency;

  @override
  int get hashCode => Object.hash(minor, currency);

  @override
  String toString() => format();
}

int _pow10(int exp) {
  var r = 1;
  for (var i = 0; i < exp; i++) {
    r *= 10;
  }
  return r;
}
