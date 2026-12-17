import 'package:squared_core/squared_core.dart';
import 'package:test/test.dart';

void main() {
  group('Money.parse', () {
    test('parses pounds and pence', () {
      expect(Money.parse('12.5', 'GBP').minor, 1250);
      expect(Money.parse('12.50', 'gbp').minor, 1250);
      expect(Money.parse('12', 'GBP').minor, 1200);
      expect(Money.parse('.99', 'GBP').minor, 99);
      expect(Money.parse('1,234.56', 'GBP').minor, 123456);
      expect(Money.parse('-3', 'GBP').minor, -300);
    });

    test('respects zero- and three-decimal currencies', () {
      expect(Money.parse('1500', 'JPY').minor, 1500);
      expect(() => Money.parse('1500.5', 'JPY'), throwsFormatException);
      expect(Money.parse('1.234', 'KWD').minor, 1234);
    });

    test('rejects junk and too many decimals', () {
      for (final bad in ['', '.', 'abc', '1.2.3', '1e5', '12.345']) {
        expect(
          () => Money.parse(bad, 'GBP'),
          throwsFormatException,
          reason: bad,
        );
      }
    });

    test('avoids floating point error', () {
      // 0.1 + 0.2 != 0.3 in doubles; it must here.
      final sum = Money.parse('0.1', 'GBP') + Money.parse('0.2', 'GBP');
      expect(sum, Money.parse('0.3', 'GBP'));
    });
  });

  group('Money formatting', () {
    test('formats with symbol and separators', () {
      expect(Money(123456, 'GBP').format(), '£1,234.56');
      expect(Money(-300, 'GBP').format(), '-£3.00');
      expect(Money(5, 'EUR').format(), '€0.05');
      expect(Money(1500, 'JPY').format(), '¥1,500');
      expect(Money(100, 'XYZ').format(), 'XYZ 1.00');
    });
  });

  test('refuses to mix currencies', () {
    expect(() => Money(1, 'GBP') + Money(1, 'EUR'), throwsArgumentError);
  });

  test('rejects bad currency codes', () {
    expect(() => Money(1, 'pounds'), throwsArgumentError);
  });
}
