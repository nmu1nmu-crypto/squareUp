import 'package:squared_core/squared_core.dart';

/// The ways someone can get paid, and how a payment was made.
enum PayoutKind {
  monzo('Monzo', 'monzo.me/'),
  revolut('Revolut', 'revolut.me/'),
  paypal('PayPal', 'paypal.me/'),
  bank('Bank transfer', '');

  const PayoutKind(this.label, this.domain);
  final String label;

  /// Shown before the username, e.g. "monzo.me/".
  final String domain;

  static PayoutKind? parse(String? s) =>
      PayoutKind.values.where((k) => k.name == s).firstOrNull;
}

/// How a recorded payment was made. Stored in payments.method.
enum PaymentMethod {
  cash('Cash'),
  bank('Bank transfer'),
  monzo('Monzo'),
  revolut('Revolut'),
  paypal('PayPal'),
  other('Other');

  const PaymentMethod(this.label);
  final String label;

  static PaymentMethod fromPayout(PayoutKind k) => switch (k) {
    PayoutKind.monzo => monzo,
    PayoutKind.revolut => revolut,
    PayoutKind.paypal => paypal,
    PayoutKind.bank => bank,
  };

  static PaymentMethod? parse(String? s) =>
      PaymentMethod.values.where((m) => m.name == s).firstOrNull;
}

/// One way a person likes to get paid: a username on a pay-link service, or
/// UK bank details.
class PayoutMethod {
  const PayoutMethod.handle(this.kind, String this.handle)
    : accountName = null,
      sortCode = null,
      accountNumber = null;

  const PayoutMethod.bank({
    required String this.accountName,
    required String this.sortCode,
    required String this.accountNumber,
  }) : kind = PayoutKind.bank,
       handle = null;

  final PayoutKind kind;
  final String? handle;
  final String? accountName;

  /// Six digits, no dashes.
  final String? sortCode;

  /// Eight digits.
  final String? accountNumber;

  /// "12-34-56".
  String get sortCodeDisplay {
    final s = sortCode ?? '';
    return s.length == 6
        ? '${s.substring(0, 2)}-${s.substring(2, 4)}-${s.substring(4)}'
        : s;
  }

  /// One line that identifies this method, e.g. "monzo.me/priya" or
  /// "Priya Shah, 12-34-56".
  String get summary => kind == PayoutKind.bank
      ? '$accountName, $sortCodeDisplay'
      : '${kind.domain}$handle';

  /// Whether [link] carries the amount, so the payer only has to confirm.
  bool fillsAmount(Money amount) => switch (kind) {
    // monzo.me only takes pounds.
    PayoutKind.monzo => amount.currency == 'GBP',
    PayoutKind.paypal => true,
    // revolut.me has no documented way to pass an amount.
    PayoutKind.revolut => false,
    PayoutKind.bank => false,
  };

  /// The pay link for [amount], or null for a bank transfer.
  /// [reference] shows on the payment where the service supports it.
  Uri? link(Money amount, {String? reference}) {
    final h = handle;
    if (h == null) return null;
    final value = plainAmount(amount);
    return switch (kind) {
      PayoutKind.monzo => Uri.https(
        'monzo.me',
        fillsAmount(amount) ? '/$h/$value' : '/$h',
        {if (reference != null && reference.isNotEmpty) 'd': reference},
      ),
      PayoutKind.paypal => Uri.https(
        'paypal.me',
        '/$h/$value${amount.currency}',
      ),
      PayoutKind.revolut => Uri.https('revolut.me', '/$h'),
      PayoutKind.bank => null,
    };
  }

  /// The amount as typed into a banking app: "55.00".
  static String plainAmount(Money amount) => amount.abs().toDecimalString();

  Map<String, Object?> toRow() => {
    'kind': kind.name,
    'handle': handle,
    'account_name': accountName,
    'sort_code': sortCode,
    'account_number': accountNumber,
  };

  static PayoutMethod? fromRow(Map<String, dynamic> row) {
    final kind = PayoutKind.parse(row['kind'] as String?);
    if (kind == null) return null;
    if (kind == PayoutKind.bank) {
      return PayoutMethod.bank(
        accountName: row['account_name'] as String? ?? '',
        sortCode: row['sort_code'] as String? ?? '',
        accountNumber: row['account_number'] as String? ?? '',
      );
    }
    final h = row['handle'] as String?;
    return h == null ? null : PayoutMethod.handle(kind, h);
  }

  /// Cleans what someone typed or pasted down to the username. Accepts a
  /// bare name ("priya", "@priya"), a link ("https://monzo.me/priya/10") or
  /// an app's share text ("Revolut: https://revolut.me/priya"). Null if no
  /// username can be found.
  static String? cleanHandle(PayoutKind kind, String input) {
    final text = input.trim();
    final valid = RegExp(r'^[A-Za-z0-9._-]{1,40}$');
    // A link anywhere in the text: take what follows the domain.
    final domains = switch (kind) {
      PayoutKind.paypal => r'paypal\.me/|paypal\.com/paypalme/',
      _ when kind.domain.isNotEmpty => RegExp.escape(kind.domain),
      _ => null,
    };
    if (domains != null) {
      final m = RegExp(
        '(?:$domains)@?([A-Za-z0-9._-]+)',
        caseSensitive: false,
      ).firstMatch(text);
      if (m != null) {
        final h = m.group(1)!;
        return valid.hasMatch(h) ? h : null;
      }
    }
    // Otherwise a bare username, maybe with an @.
    final h = text.replaceFirst(RegExp(r'^@'), '');
    return valid.hasMatch(h) ? h : null;
  }
}

/// Order the payer sees them in: links that fill the amount first.
List<PayoutMethod> sortForPaying(List<PayoutMethod> methods, Money amount) {
  int rank(PayoutMethod m) =>
      (m.fillsAmount(amount) ? 0 : 10) + PayoutKind.values.indexOf(m.kind);
  return [...methods]..sort((a, b) => rank(a).compareTo(rank(b)));
}
