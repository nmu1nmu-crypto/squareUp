import 'dart:math';

import 'package:squared_core/squared_core.dart';
import 'package:test/test.dart';

void main() {
  group('computeBalances', () {
    test('one payer, equal split', () {
      final b = computeBalances(
        expenses: [
          LedgerExpense(
            currency: 'GBP',
            paid: {'tom': 3000},
            owed: splitEqual(3000, ['tom', 'james', 'sarah']),
          ),
        ],
      );
      expect(b, {
        'GBP': {'tom': 2000, 'james': -1000, 'sarah': -1000},
      });
    });

    test('multiple payers', () {
      final b = computeBalances(
        expenses: [
          LedgerExpense(
            currency: 'GBP',
            paid: {'tom': 6000, 'james': 3000},
            owed: splitEqual(9000, ['tom', 'james', 'sarah']),
          ),
        ],
      );
      expect(b['GBP'], {'tom': 3000, 'james': 0, 'sarah': -3000});
    });

    test('keeps currencies separate', () {
      final b = computeBalances(
        expenses: [
          LedgerExpense(
            currency: 'GBP',
            paid: {'a': 1000},
            owed: {'a': 500, 'b': 500},
          ),
          LedgerExpense(
            currency: 'EUR',
            paid: {'b': 2000},
            owed: {'a': 1000, 'b': 1000},
          ),
        ],
      );
      expect(b, {
        'GBP': {'a': 500, 'b': -500},
        'EUR': {'b': 1000, 'a': -1000},
      });
    });

    test('payments settle balances', () {
      final b = computeBalances(
        expenses: [
          LedgerExpense(
            currency: 'GBP',
            paid: {'a': 1000},
            owed: {'a': 500, 'b': 500},
          ),
        ],
        payments: [
          LedgerPayment(from: 'b', to: 'a', amount: 500, currency: 'GBP'),
        ],
      );
      expect(b['GBP'], {'a': 0, 'b': 0});
    });

    test('rejects unbalanced expenses and self-payments', () {
      expect(
        () => LedgerExpense(
          currency: 'GBP',
          paid: {'a': 1000},
          owed: {'a': 400, 'b': 500},
        ),
        throwsArgumentError,
      );
      expect(
        () => LedgerPayment(from: 'a', to: 'a', amount: 1, currency: 'GBP'),
        throwsArgumentError,
      );
    });
  });

  group('simplifyDebts', () {
    test('the plan example: chains collapse', () {
      // Sarah owes James 12, James owes Tom 12 -> Sarah pays Tom 12.
      final t = simplifyDebts({'tom': 1200, 'james': 0, 'sarah': -1200});
      expect(t, [const Transfer('sarah', 'tom', 1200)]);
    });

    test('settled group needs no payments', () {
      expect(simplifyDebts({'a': 0, 'b': 0}), isEmpty);
      expect(simplifyDebts(<String, int>{}), isEmpty);
    });

    test('one creditor, many debtors', () {
      final t = simplifyDebts({'a': 3000, 'b': -1000, 'c': -1000, 'd': -1000});
      expect(t, [
        const Transfer('b', 'a', 1000),
        const Transfer('c', 'a', 1000),
        const Transfer('d', 'a', 1000),
      ]);
    });

    test('rejects balances that do not sum to zero', () {
      expect(() => simplifyDebts({'a': 1, 'b': 0}), throwsArgumentError);
    });

    test('fuzz: always settles, never more than n-1 payments', () {
      final rng = Random(7);
      for (var i = 0; i < 2000; i++) {
        final n = rng.nextInt(10) + 2;
        final people = List.generate(n, (j) => 'p$j');
        final expenses = List.generate(rng.nextInt(8) + 1, (_) {
          final total = rng.nextInt(50000) + 1;
          final payer = people[rng.nextInt(n)];
          final involved = people.where((_) => rng.nextBool()).toList();
          if (involved.isEmpty) involved.add(payer);
          return LedgerExpense(
            currency: 'GBP',
            paid: {payer: total},
            owed: splitEqual(total, involved),
          );
        });
        final balances = computeBalances(expenses: expenses)['GBP']!;
        final transfers = simplifyDebts(balances);
        expect(transfers.length, lessThanOrEqualTo(n - 1));
        final after = computeBalances(
          expenses: expenses,
          payments: [
            for (final t in transfers)
              LedgerPayment(
                from: t.from,
                to: t.to,
                amount: t.amount,
                currency: 'GBP',
              ),
          ],
        )['GBP']!;
        expect(after.values.every((v) => v == 0), isTrue);
        expect(transfers.every((t) => t.amount > 0), isTrue);
      }
    });
  });

  group('directDebts', () {
    test('Christmas Meal: each debt from the bills, not simplified', () {
      final expenses = [
        LedgerExpense(
          currency: 'GBP',
          paid: {'me': 10000},
          owed: {'sue': 5000, 'me': 5000},
        ),
        LedgerExpense(
          currency: 'GBP',
          paid: {'me': 2000},
          owed: {'sue': 1000, 'me': 1000},
        ),
        LedgerExpense(
          currency: 'GBP',
          paid: {'manoj': 3000},
          owed: {'manoj': 1000, 'sue': 1000, 'me': 1000},
        ),
      ];
      final d = directDebts(expenses: expenses)['GBP']!;
      expect(d.first, const Transfer('sue', 'me', 6000));
      expect(
        d,
        unorderedEquals([
          const Transfer('sue', 'me', 6000),
          const Transfer('me', 'manoj', 1000),
          const Transfer('sue', 'manoj', 1000),
        ]),
      );
      // Same balances as the simplified view.
      final b = computeBalances(expenses: expenses)['GBP']!;
      final net = <String, int>{};
      for (final t in d) {
        net[t.from] = (net[t.from] ?? 0) - t.amount;
        net[t.to] = (net[t.to] ?? 0) + t.amount;
      }
      expect(net, {
        for (final e in b.entries)
          if (e.value != 0) e.key: e.value,
      });
    });

    test('payments reduce and can reverse a debt; two payers split it', () {
      final d = directDebts(
        expenses: [
          LedgerExpense(
            currency: 'GBP',
            paid: {'a': 600, 'b': 300},
            owed: {'a': 300, 'b': 300, 'c': 300},
          ),
        ],
        payments: [
          LedgerPayment(from: 'c', to: 'a', amount: 200, currency: 'GBP'),
          LedgerPayment(from: 'b', to: 'a', amount: 250, currency: 'GBP'),
        ],
      )['GBP']!;
      // c's 200 to a is paid. b paid a 250 against 200 owed, and a owes b 100
      // for its part of b's payment: a now owes b 150.
      expect(d, [const Transfer('a', 'b', 150), const Transfer('c', 'b', 100)]);
    });
  });
}
