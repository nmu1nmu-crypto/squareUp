import 'dart:math';

import 'package:squared_core/squared_core.dart';
import 'package:test/test.dart';

void main() {
  final rates = ExchangeRates(
    base: 'USD',
    perBase: {'GBP': 0.8, 'EUR': 0.9, 'JPY': 150, 'KWD': 0.3, 'PKR': 280.5},
  );

  group('convert', () {
    test('same currency is untouched', () {
      expect(rates.convert(Money(1234, 'GBP'), 'GBP'), Money(1234, 'GBP'));
    });

    test('cross rates through the base', () {
      // €9.00 -> $10.00 -> £8.00
      expect(rates.convert(Money(900, 'EUR'), 'GBP'), Money(800, 'GBP'));
    });

    test('handles different decimal places', () {
      // ¥1,500 = $10 = £8.00
      expect(rates.convert(Money(1500, 'JPY'), 'GBP'), Money(800, 'GBP'));
      // £8.00 = $10 = ¥1,500
      expect(rates.convert(Money(800, 'GBP'), 'JPY'), Money(1500, 'JPY'));
      // $10 = 3.000 KWD
      expect(rates.convert(Money(1000, 'USD'), 'KWD'), Money(3000, 'KWD'));
    });

    test('rounds half away from zero', () {
      // 1p GBP = 1.125 US cents -> 1; 3p = 3.75 -> 4; -3p -> -4
      expect(rates.convert(Money(1, 'GBP'), 'USD').minor, 1);
      expect(rates.convert(Money(3, 'GBP'), 'USD').minor, 4);
      expect(rates.convert(Money(-3, 'GBP'), 'USD').minor, -4);
    });

    test('unknown currency is an error', () {
      expect(() => rates.convert(Money(1, 'CHF'), 'GBP'), throwsStateError);
    });

    test('rejects bad rates', () {
      expect(
        () => ExchangeRates(base: 'USD', perBase: {'GBP': 0}),
        throwsArgumentError,
      );
    });
  });

  group('convertBalances', () {
    test('keeps the total at exactly zero', () {
      // €10 split three ways: +6.67, -3.33, -3.34 style values.
      final b = {'a': 667, 'b': -333, 'c': -334};
      final r = rates.convertBalances(b, 'EUR', 'GBP');
      expect(r.values.reduce((x, y) => x + y), 0);
      expect(r, {'a': 593, 'b': -296, 'c': -297});
    });

    test('fuzz: always sums to zero and within 1 unit of exact', () {
      final rng = Random(3);
      final codes = ['GBP', 'EUR', 'USD', 'JPY', 'KWD', 'PKR'];
      for (var i = 0; i < 3000; i++) {
        final n = rng.nextInt(8) + 2;
        final vals = List.generate(n - 1, (_) => rng.nextInt(200000) - 100000);
        vals.add(-vals.fold(0, (a, b) => a + b));
        final b = {for (var j = 0; j < n; j++) j: vals[j]};
        final from = codes[rng.nextInt(codes.length)];
        final to = codes[rng.nextInt(codes.length)];
        final r = rates.convertBalances(b, from, to);
        expect(r.values.fold(0, (a, b) => a + b), 0);
        for (final k in b.keys) {
          final exact = rates.convert(Money(b[k]!, from), to).minor;
          expect((r[k]! - exact).abs(), lessThanOrEqualTo(1));
        }
      }
    });
  });

  test('consolidate: settle a mixed-currency trip in pounds', () {
    final perCurrency = computeBalances(
      expenses: [
        LedgerExpense(
          currency: 'GBP',
          paid: {'me': 9600},
          owed: splitEqual(9600, ['me', 'tom', 'sarah']),
        ),
        LedgerExpense(
          currency: 'EUR',
          paid: {'sarah': 9000},
          owed: splitEqual(9000, ['me', 'tom', 'sarah']),
        ),
      ],
    );
    final inGbp = rates.consolidate(perCurrency, 'GBP');
    // GBP: me +6400, tom -3200, sarah -3200
    // EUR: sarah +6000, me -3000, tom -3000  -> GBP +5333, -2667, -2666
    expect(inGbp.values.reduce((a, b) => a + b), 0);
    expect(inGbp['tom'], -3200 - 2667);
    final transfers = simplifyDebts(inGbp);
    expect(transfers.length, lessThanOrEqualTo(2));
  });

  test('country defaults', () {
    expect(currencyForCountry('GB'), 'GBP');
    expect(currencyForCountry('pk'), 'PKR');
    expect(currencyForCountry('FR'), 'EUR');
    expect(currencyForCountry(null), 'USD');
    expect(currencyForCountry('ZZ'), 'USD');
  });
}
