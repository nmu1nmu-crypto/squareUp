import 'package:squared_core/squared_core.dart';

/// The Add Expense form's state, turned into exact per-person amounts.
///
/// Kept separate from the widget so the rules can be unit tested.
class SplitDraft {
  SplitDraft({
    required this.currency,
    required this.participants,
    required this.payers,
    this.amountText = '',
    this.method = SplitMethod.equal,
    Map<String, String>? inputs,
    Map<String, String>? payerInputs,
  }) : inputs = inputs ?? {},
       payerInputs = payerInputs ?? {};

  String amountText;
  String currency;
  SplitMethod method;

  /// Member ids taking part, in display order (this order breaks rounding
  /// ties, so the first person listed gets any spare penny first).
  List<String> participants;

  /// Member ids who paid. With more than one, [payerInputs] holds amounts.
  List<String> payers;

  /// Per-member text typed for percentage / exact / shares splits.
  final Map<String, String> inputs;
  final Map<String, String> payerInputs;

  SplitResult compute() {
    final int total;
    try {
      total = Money.parse(amountText, currency).minor;
    } on FormatException {
      return const SplitResult.error('Enter an amount');
    }
    if (total <= 0) return const SplitResult.error('Enter an amount');
    if (participants.isEmpty) {
      return const SplitResult.error('Choose who took part');
    }
    if (payers.isEmpty) return const SplitResult.error('Choose who paid');

    // Who paid.
    final Map<String, int> paid;
    if (payers.length == 1) {
      paid = {payers.single: total};
    } else {
      final amounts = <String, int>{};
      for (final p in payers) {
        final v = _money(payerInputs[p]);
        if (v == null || v <= 0) {
          return const SplitResult.error('Enter how much each payer paid');
        }
        amounts[p] = v;
      }
      final sum = amounts.values.fold(0, (a, b) => a + b);
      if (sum != total) {
        return SplitResult.error(
          'Payers add up to ${Money(sum, currency).format()}, '
          'not ${Money(total, currency).format()}',
        );
      }
      paid = amounts;
    }

    // Who owes what. A blank % or share must not count as a number: a
    // blank % read as -0.01% made "25, 25, 25, 25, blank" report 99.99%.
    if ((method == SplitMethod.percentage &&
            participants.any((p) => _basisPoints(inputs[p]) == null)) ||
        (method == SplitMethod.shares &&
            participants.any(
              (p) => (int.tryParse(inputs[p]?.trim() ?? '') ?? -1) < 0,
            ))) {
      return const SplitResult.error('Fill in a value for everyone');
    }
    try {
      final owed = switch (method) {
        SplitMethod.equal => splitEqual(total, participants),
        SplitMethod.percentage => splitByPercent(total, {
          for (final p in participants) p: _basisPoints(inputs[p]) ?? -1,
        }),
        SplitMethod.shares => splitByShares(total, {
          for (final p in participants) p: int.tryParse(inputs[p] ?? '') ?? -1,
        }),
        SplitMethod.exact => splitExact(total, {
          for (final p in participants) p: _money(inputs[p]) ?? 0,
        }),
      };
      return SplitResult(
        total: total,
        paid: paid,
        owed: owed,
        inputs: switch (method) {
          SplitMethod.percentage => {
            for (final p in participants) p: _basisPoints(inputs[p])!,
          },
          SplitMethod.shares => {
            for (final p in participants) p: int.parse(inputs[p]!),
          },
          _ => const {},
        },
      );
    } on SplitException catch (e) {
      if (method == SplitMethod.exact) {
        final sum = participants
            .map((p) => _money(inputs[p]) ?? 0)
            .fold(0, (a, b) => a + b);
        return SplitResult.error(
          '${Money(total - sum, currency).format()} left to assign',
        );
      }
      if (e.message.contains('negative')) {
        return const SplitResult.error('Fill in a value for everyone');
      }
      return SplitResult.error(e.message);
    }
  }

  int? _money(String? text) {
    if (text == null || text.trim().isEmpty) return null;
    try {
      return Money.parse(text, currency).minor;
    } on FormatException {
      return null;
    }
  }

  /// "33.33" -> 3333 basis points.
  static int? _basisPoints(String? text) {
    if (text == null || text.trim().isEmpty) return null;
    try {
      // Reuse the decimal parser with a 2-decimal pseudo currency.
      final v = Money.parse(text, 'XXX').minor;
      return v < 0 ? null : v;
    } on FormatException {
      return null;
    }
  }
}

class SplitResult {
  const SplitResult({
    required this.total,
    required this.paid,
    required this.owed,
    this.inputs = const {},
  }) : error = null;

  const SplitResult.error(this.error)
    : total = 0,
      paid = const {},
      owed = const {},
      inputs = const {};

  final String? error;
  final int total;
  final Map<String, int> paid;
  final Map<String, int> owed;
  final Map<String, int> inputs;

  bool get isValid => error == null;
}
