import 'balances.dart';
import 'split.dart';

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

/// Who owes whom straight from the bills, without simplifying: each
/// person's share of an expense is owed to whoever paid it (split in
/// proportion to what each payer put in), payments between two people
/// reduce what one owes the other, and each pair is then netted.
///
/// More payments than [simplifyDebts] in general, but each one matches a
/// real debt ("You owe Manoj £10 for Food"). Every member's transfers still
/// add up to their balance. Per currency; largest first.
Map<String, List<Transfer<K>>> directDebts<K>({
  Iterable<LedgerExpense<K>> expenses = const [],
  Iterable<LedgerPayment<K>> payments = const [],
}) {
  // owes[currency][(debtor, creditor)] in minor units.
  final owes = <String, Map<(K, K), int>>{};
  void add(String currency, K from, K to, int amount) {
    if (from == to || amount == 0) return;
    final bucket = owes.putIfAbsent(currency, () => {});
    bucket[(from, to)] = (bucket[(from, to)] ?? 0) + amount;
  }

  for (final e in expenses) {
    final payers = {
      for (final p in e.paid.entries)
        if (p.value > 0) p.key: p.value,
    };
    if (payers.isEmpty) continue;
    final shares = {
      for (final s in e.owed.entries)
        if (s.value != 0) s.key: s.value,
    };
    if (shares.values.every((v) => v > 0) &&
        shares.values.fold<int>(0, (a, b) => a + b) ==
            payers.values.fold<int>(0, (a, b) => a + b)) {
      // Each share goes to the payers in proportion to what they put in,
      // rounded so that every share AND every payer's total come out exact
      // (rounding each share on its own could leave a payer a penny short).
      jointAllocate(
        shares,
        payers,
      ).forEach((pair, part) => add(e.currency, pair.$1, pair.$2, part));
    } else {
      for (final share in shares.entries) {
        final parts = allocate(share.value, payers);
        parts.forEach((payer, part) => add(e.currency, share.key, payer, part));
      }
    }
  }
  for (final p in payments) {
    // Paying someone is the same as them owing you that amount back.
    add(p.currency, p.to, p.from, p.amount);
  }

  final result = <String, List<Transfer<K>>>{};
  owes.forEach((currency, bucket) {
    final done = <(K, K)>{};
    final transfers = <Transfer<K>>[];
    for (final pair in bucket.keys) {
      if (done.contains(pair)) continue;
      final back = (pair.$2, pair.$1);
      done
        ..add(pair)
        ..add(back);
      final net = bucket[pair]! - (bucket[back] ?? 0);
      if (net > 0) transfers.add(Transfer(pair.$1, pair.$2, net));
      if (net < 0) transfers.add(Transfer(pair.$2, pair.$1, -net));
    }
    transfers.sort((a, b) => b.amount.compareTo(a.amount));
    result[currency] = transfers;
  });
  return result;
}

/// Fills a table of whole numbers whose rows add up to [rows] and columns to
/// [cols] (both positive, same total), each cell as close as possible to
/// row * col / total. Returns cell values keyed by (row, col), zeros left
/// out. Ties go to the earlier row, then column, so it is deterministic.
Map<(R, C), int> jointAllocate<R, C>(Map<R, int> rows, Map<C, int> cols) {
  final total = BigInt.from(rows.values.fold<int>(0, (a, b) => a + b));
  if (total != BigInt.from(cols.values.fold<int>(0, (a, b) => a + b))) {
    throw ArgumentError('Rows and columns must have the same total');
  }
  final rk = rows.keys.toList();
  final ck = cols.keys.toList();
  final cell = <(int, int), int>{};
  final rem = <(int, int), BigInt>{};
  final rowLeft = List<int>.filled(rk.length, 0);
  final colLeft = List<int>.filled(ck.length, 0);
  for (var i = 0; i < rk.length; i++) {
    for (var j = 0; j < ck.length; j++) {
      final x = BigInt.from(rows[rk[i]]!) * BigInt.from(cols[ck[j]]!);
      final q = (x ~/ total).toInt();
      cell[(i, j)] = q;
      rem[(i, j)] = x.remainder(total);
      rowLeft[i] += q;
      colLeft[j] += q;
    }
  }
  for (var i = 0; i < rk.length; i++) {
    rowLeft[i] = rows[rk[i]]! - rowLeft[i];
  }
  for (var j = 0; j < ck.length; j++) {
    colLeft[j] = cols[ck[j]]! - colLeft[j];
  }
  // Hand out the missing units, biggest remainder first, to cells whose row
  // and column both still need one. Any units left after that (rare) go
  // wherever both still need them, so the totals always come out exact.
  final order = cell.keys.toList()
    ..sort((a, b) {
      final c = rem[b]!.compareTo(rem[a]!);
      if (c != 0) return c;
      final r = a.$1.compareTo(b.$1);
      return r != 0 ? r : a.$2.compareTo(b.$2);
    });
  for (final k in order) {
    if (rowLeft[k.$1] > 0 && colLeft[k.$2] > 0 && rem[k]! > BigInt.zero) {
      cell[k] = cell[k]! + 1;
      rowLeft[k.$1]--;
      colLeft[k.$2]--;
    }
  }
  for (var i = 0; i < rk.length; i++) {
    for (var j = 0; j < ck.length && rowLeft[i] > 0; j++) {
      final n = rowLeft[i] < colLeft[j] ? rowLeft[i] : colLeft[j];
      if (n <= 0) continue;
      cell[(i, j)] = cell[(i, j)]! + n;
      rowLeft[i] -= n;
      colLeft[j] -= n;
    }
  }
  return {
    for (final e in cell.entries)
      if (e.value != 0) (rk[e.key.$1], ck[e.key.$2]): e.value,
  };
}
