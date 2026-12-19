/// One expense as the balance engine sees it.
///
/// [paid] is who put money in (supports several payers) and [owed] is each
/// person's share. Both are in minor units of [currency] and must each sum to
/// the same total.
class LedgerExpense<K> {
  LedgerExpense({
    required this.currency,
    required this.paid,
    required this.owed,
  }) {
    final p = paid.values.fold<int>(0, (a, b) => a + b);
    final o = owed.values.fold<int>(0, (a, b) => a + b);
    if (p != o) {
      throw ArgumentError(
        'Expense does not balance: paid $p but shares total $o',
      );
    }
  }

  final String currency;
  final Map<K, int> paid;
  final Map<K, int> owed;

  int get total => paid.values.fold<int>(0, (a, b) => a + b);
}

/// A settle-up payment: [from] handed [amount] minor units to [to].
class LedgerPayment<K> {
  LedgerPayment({
    required this.from,
    required this.to,
    required this.amount,
    required this.currency,
  }) {
    if (from == to) throw ArgumentError('Cannot pay yourself');
    if (amount <= 0) throw ArgumentError('Payment must be positive');
  }

  final K from;
  final K to;
  final int amount;
  final String currency;
}

/// Net balance for each member, grouped by currency.
///
/// Positive means the group owes that member money; negative means they owe.
/// Every currency's balances sum to zero. Members whose balance is zero are
/// kept so the UI can show "settled up".
Map<String, Map<K, int>> computeBalances<K>({
  Iterable<LedgerExpense<K>> expenses = const [],
  Iterable<LedgerPayment<K>> payments = const [],
}) {
  final result = <String, Map<K, int>>{};
  void add(String currency, K member, int delta) {
    final bucket = result.putIfAbsent(currency, () => <K, int>{});
    bucket[member] = (bucket[member] ?? 0) + delta;
  }

  for (final e in expenses) {
    e.paid.forEach((m, v) => add(e.currency, m, v));
    e.owed.forEach((m, v) => add(e.currency, m, -v));
  }
  for (final p in payments) {
    // Paying someone reduces what you owe (raises your balance) and reduces
    // what they are owed.
    add(p.currency, p.from, p.amount);
    add(p.currency, p.to, -p.amount);
  }
  return result;
}
