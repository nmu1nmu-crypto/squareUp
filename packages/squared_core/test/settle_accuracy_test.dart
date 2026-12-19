// Randomised checks that settling up is exact: whatever the bills look like,
// recording the suggested payments (simplified or not) leaves every person
// on exactly zero, to the penny, and never asks anyone to pay more than they
// owe.
import 'dart:math';

import 'package:squared_core/squared_core.dart';
import 'package:test/test.dart';

/// A random group's bills and payments in one currency.
({List<LedgerExpense<String>> expenses, List<LedgerPayment<String>> payments})
randomLedger(Random r, {String currency = 'GBP'}) {
  final people = [for (var i = 0; i < 2 + r.nextInt(7); i++) 'p$i'];
  final expenses = <LedgerExpense<String>>[];
  for (var i = 0; i < 1 + r.nextInt(12); i++) {
    final total = 1 + r.nextInt(50000);
    final payers = (people.toList()..shuffle(r)).take(1 + r.nextInt(2));
    final sharers = (people.toList()..shuffle(r)).take(
      1 + r.nextInt(people.length),
    );
    expenses.add(
      LedgerExpense(
        currency: currency,
        paid: splitEqual(total, payers.toList()),
        owed: r.nextBool()
            ? splitEqual(total, sharers.toList())
            : splitByShares(total, {
                for (final s in sharers) s: 1 + r.nextInt(4),
              }),
      ),
    );
  }
  final payments = <LedgerPayment<String>>[];
  for (var i = 0; i < r.nextInt(3); i++) {
    final pair = (people.toList()..shuffle(r)).take(2).toList();
    payments.add(
      LedgerPayment(
        from: pair[0],
        to: pair[1],
        amount: 1 + r.nextInt(5000),
        currency: currency,
      ),
    );
  }
  return (expenses: expenses, payments: payments);
}

Map<String, int> afterPaying(
  Map<String, int> balances,
  List<Transfer<String>> transfers,
) {
  final out = Map.of(balances);
  for (final t in transfers) {
    out[t.from] = (out[t.from] ?? 0) + t.amount;
    out[t.to] = (out[t.to] ?? 0) - t.amount;
  }
  return out;
}

void main() {
  const runs = 2000;

  test('simplified payments settle every group exactly', () {
    final r = Random(7);
    for (var run = 0; run < runs; run++) {
      final l = randomLedger(r);
      final b =
          computeBalances(expenses: l.expenses, payments: l.payments)['GBP'] ??
          {};
      final t = simplifyDebts(b);
      final after = afterPaying(b, t);
      expect(after.values.every((v) => v == 0), isTrue, reason: 'run $run');
      final nonZero = b.values.where((v) => v != 0).length;
      // Fewest payments: never more than one less than the people involved.
      expect(t.length, lessThanOrEqualTo(max(0, nonZero - 1)));
      for (final x in t) {
        expect(x.amount, greaterThan(0));
        // Only people who owe pay, and nobody pays more than they owe.
        expect(b[x.from]!, lessThan(0));
        expect(b[x.to]!, greaterThan(0));
      }
      for (final e in b.entries) {
        final paid = t
            .where((x) => x.from == e.key)
            .fold(0, (a, x) => a + x.amount);
        final got = t
            .where((x) => x.to == e.key)
            .fold(0, (a, x) => a + x.amount);
        expect(got - paid, e.value, reason: 'run $run ${e.key}');
      }
    }
  });

  test('direct (not simplified) debts settle every group exactly', () {
    final r = Random(11);
    for (var run = 0; run < runs; run++) {
      final l = randomLedger(r);
      final b =
          computeBalances(expenses: l.expenses, payments: l.payments)['GBP'] ??
          {};
      final t =
          directDebts(expenses: l.expenses, payments: l.payments)['GBP'] ??
          const [];
      expect(
        afterPaying(b, t).values.every((v) => v == 0),
        isTrue,
        reason: 'run $run',
      );
      // At most one payment per pair of people.
      final pairs = {
        for (final x in t) ([x.from, x.to]..sort()).join('|'),
      };
      expect(pairs.length, t.length);
    }
  });

  test('converting to the settle currency keeps balances summing to zero', () {
    final rates = ExchangeRates(
      base: 'EUR',
      perBase: const {'GBP': 0.8571, 'USD': 1.0832, 'JPY': 162.37},
    );
    final r = Random(3);
    for (var run = 0; run < runs; run++) {
      final eur = randomLedger(r, currency: 'EUR');
      final usd = randomLedger(r, currency: 'USD');
      final b = computeBalances(
        expenses: [...eur.expenses, ...usd.expenses],
        payments: [...eur.payments, ...usd.payments],
      );
      for (final to in ['GBP', 'JPY', 'EUR']) {
        final c = rates.consolidate(b, to);
        expect(c.values.fold(0, (a, v) => a + v), 0, reason: 'run $run $to');
        // Settling the converted balances squares everyone in [to].
        expect(
          afterPaying(c, simplifyDebts(c)).values.every((v) => v == 0),
          isTrue,
        );
      }
    }
  });

  test('worked example: simplify reroutes a chain into one payment', () {
    // Ann paid £60 dinner for Ann+Ben; Ben paid £60 taxi for Ben+Cat.
    final expenses = [
      LedgerExpense(
        currency: 'GBP',
        paid: {'ann': 6000},
        owed: {'ann': 3000, 'ben': 3000},
      ),
      LedgerExpense(
        currency: 'GBP',
        paid: {'ben': 6000},
        owed: {'ben': 3000, 'cat': 3000},
      ),
    ];
    final b = computeBalances(expenses: expenses)['GBP']!;
    expect(b, {'ann': 3000, 'ben': 0, 'cat': -3000});
    expect(simplifyDebts(b), [const Transfer('cat', 'ann', 3000)]);
    expect(directDebts(expenses: expenses)['GBP'], [
      const Transfer('ben', 'ann', 3000),
      const Transfer('cat', 'ben', 3000),
    ]);
  });
  test(
    'not simplified: several payers each get back exactly what they paid',
    () {
      // Ann paid 2p, Ben 1p, for three people. Rounding each share on its own
      // used to send all 3p to Ann and leave Ben a penny short.
      final e = [
        LedgerExpense(
          currency: 'GBP',
          paid: {'ann': 2, 'ben': 1},
          owed: {'cat': 1, 'dan': 1, 'eve': 1},
        ),
      ];
      final t = directDebts(expenses: e)['GBP']!;
      int got(String k) =>
          t.where((x) => x.to == k).fold(0, (a, x) => a + x.amount);
      expect(got('ann'), 2);
      expect(got('ben'), 1);
    },
  );

  test('jointAllocate keeps every row and column total exact', () {
    final r = Random(5);
    for (var run = 0; run < runs; run++) {
      final total = 1 + r.nextInt(100000);
      final rows = splitByShares(total, {
        for (var i = 0; i < 1 + r.nextInt(8); i++) i: 1 + r.nextInt(9),
      })..removeWhere((_, v) => v == 0);
      final cols = splitByShares(total, {
        for (var i = 0; i < 1 + r.nextInt(4); i++) 'c$i': 1 + r.nextInt(9),
      })..removeWhere((_, v) => v == 0);
      final m = jointAllocate(rows, cols);
      for (final k in rows.keys) {
        expect(
          m.entries.where((e) => e.key.$1 == k).fold(0, (a, e) => a + e.value),
          rows[k],
        );
      }
      for (final k in cols.keys) {
        expect(
          m.entries.where((e) => e.key.$2 == k).fold(0, (a, e) => a + e.value),
          cols[k],
        );
      }
    }
  });
}
