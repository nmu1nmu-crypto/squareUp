/// A suggested settle-up payment: [from] should pay [to] [amount] minor units.
class Transfer<K> {
  const Transfer(this.from, this.to, this.amount);
  final K from;
  final K to;
  final int amount;

  @override
  bool operator ==(Object other) =>
      other is Transfer<K> &&
      other.from == from &&
      other.to == to &&
      other.amount == amount;

  @override
  int get hashCode => Object.hash(from, to, amount);

  @override
  String toString() => '$from -> $to: $amount';
}

/// Turns net balances (for one currency) into a short list of payments that
/// settles everyone up.
///
/// Uses the greedy method: repeatedly match the person owed the most with the
/// person who owes the most. This needs at most n - 1 payments for n people
/// and is what users expect ("James pays Tom £12"). Ties are broken by the
/// iteration order of [balances], so the output is deterministic.
///
/// Throws if the balances do not sum to zero.
List<Transfer<K>> simplifyDebts<K>(Map<K, int> balances) {
  final sum = balances.values.fold<int>(0, (a, b) => a + b);
  if (sum != 0) {
    throw ArgumentError('Balances must sum to zero, got $sum');
  }
  final order = {for (final (i, k) in balances.keys.indexed) k: i};
  final creditors = <_Entry<K>>[];
  final debtors = <_Entry<K>>[];
  balances.forEach((k, v) {
    if (v > 0) creditors.add(_Entry(k, v, order[k]!));
    if (v < 0) debtors.add(_Entry(k, -v, order[k]!));
  });

  int byAmountThenOrder(_Entry<K> a, _Entry<K> b) {
    final c = b.amount.compareTo(a.amount);
    return c != 0 ? c : a.order.compareTo(b.order);
  }

  final transfers = <Transfer<K>>[];
  while (creditors.isNotEmpty && debtors.isNotEmpty) {
    creditors.sort(byAmountThenOrder);
    debtors.sort(byAmountThenOrder);
    final c = creditors.first;
    final d = debtors.first;
    final amount = c.amount < d.amount ? c.amount : d.amount;
    transfers.add(Transfer(d.key, c.key, amount));
    c.amount -= amount;
    d.amount -= amount;
    if (c.amount == 0) creditors.removeAt(0);
    if (d.amount == 0) debtors.removeAt(0);
  }
  return transfers;
}

class _Entry<K> {
  _Entry(this.key, this.amount, this.order);
  final K key;
  int amount;
  final int order;
}
