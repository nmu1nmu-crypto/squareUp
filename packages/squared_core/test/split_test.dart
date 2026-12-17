import 'dart:math';

import 'package:squared_core/squared_core.dart';
import 'package:test/test.dart';

int sum(Map<Object?, int> m) => m.values.fold(0, (a, b) => a + b);

void main() {
  group('splitEqual', () {
    test('£10 three ways is 334, 333, 333', () {
      expect(splitEqual(1000, ['a', 'b', 'c']), {'a': 334, 'b': 333, 'c': 333});
    });

    test('order decides who gets the extra penny', () {
      expect(splitEqual(1000, ['c', 'b', 'a']), {'c': 334, 'b': 333, 'a': 333});
    });

    test('£0.02 four ways', () {
      expect(splitEqual(2, ['a', 'b', 'c', 'd']), {
        'a': 1,
        'b': 1,
        'c': 0,
        'd': 0,
      });
    });

    test('negative totals (refunds) split symmetrically', () {
      expect(splitEqual(-1000, ['a', 'b', 'c']), {
        'a': -334,
        'b': -333,
        'c': -333,
      });
    });

    test('rejects duplicates and empty lists', () {
      expect(() => splitEqual(100, ['a', 'a']), throwsA(isA<SplitException>()));
      expect(() => splitEqual(100, <String>[]), throwsA(isA<SplitException>()));
    });
  });

  group('splitByPercent', () {
    test('33.33/33.33/33.34 of £100', () {
      final r = splitByPercent(10000, {'a': 3333, 'b': 3333, 'c': 3334});
      expect(r, {'a': 3333, 'b': 3333, 'c': 3334});
    });

    test('remainders go to largest fraction', () {
      // 10% of 999 = 99.9, 90% = 899.1 -> 100 and 899.
      expect(splitByPercent(999, {'a': 1000, 'b': 9000}), {'a': 100, 'b': 899});
    });

    test('must add to 100%', () {
      expect(
        () => splitByPercent(100, {'a': 5000, 'b': 4000}),
        throwsA(isA<SplitException>()),
      );
    });
  });

  group('splitByShares', () {
    test('2 nights vs 3 nights of £250', () {
      expect(splitByShares(25000, {'a': 2, 'b': 3}), {'a': 10000, 'b': 15000});
    });

    test('zero-share members get nothing, even leftover pennies', () {
      final r = splitByShares(101, {'a': 0, 'b': 1, 'c': 1});
      expect(r, {'a': 0, 'b': 51, 'c': 50});
    });
  });

  group('splitExact', () {
    test('accepts amounts that add up', () {
      expect(splitExact(1000, {'a': 600, 'b': 400}), {'a': 600, 'b': 400});
    });

    test('says how much is left', () {
      expect(
        () => splitExact(1000, {'a': 600, 'b': 300}),
        throwsA(
          isA<SplitException>().having(
            (e) => e.message,
            'message',
            contains('100 left'),
          ),
        ),
      );
    });
  });

  test('allocate always sums exactly and is within 1p of fair (fuzz)', () {
    final rng = Random(42);
    for (var i = 0; i < 5000; i++) {
      final n = rng.nextInt(12) + 1;
      final total = rng.nextInt(10000000) - 1000000;
      final weights = {
        for (var j = 0; j < n; j++) j: rng.nextInt(10000) + (j == 0 ? 1 : 0),
      };
      final r = allocate(total, weights);
      expect(sum(r), total);
      final wsum = sum(weights);
      for (final k in weights.keys) {
        final exact = total * weights[k]! / wsum;
        expect((r[k]! - exact).abs(), lessThan(1.0 + 1e-9));
      }
      // Deterministic.
      expect(allocate(total, weights), r);
    }
  });
}
