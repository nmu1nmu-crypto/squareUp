import 'package:flutter_test/flutter_test.dart';
import 'package:squared/src/screens/split_draft.dart';
import 'package:squared_core/squared_core.dart';

void main() {
  SplitDraft draft({
    String amount = '10',
    SplitMethod method = SplitMethod.equal,
    Map<String, String>? inputs,
    List<String> payers = const ['a'],
    Map<String, String>? payerInputs,
  }) => SplitDraft(
    currency: 'GBP',
    participants: ['a', 'b', 'c'],
    payers: [...payers],
    amountText: amount,
    method: method,
    inputs: inputs,
    payerInputs: payerInputs,
  );

  test('equal split of £10 between three', () {
    final r = draft().compute();
    expect(r.isValid, isTrue);
    expect(r.owed, {'a': 334, 'b': 333, 'c': 333});
    expect(r.paid, {'a': 1000});
  });

  test('missing amount', () {
    expect(draft(amount: '').compute().error, 'Enter an amount');
    expect(draft(amount: '0').compute().error, 'Enter an amount');
  });

  test('percentages with decimals', () {
    final r = draft(
      method: SplitMethod.percentage,
      inputs: {'a': '33.33', 'b': '33.33', 'c': '33.34'},
    ).compute();
    expect(r.owed, {'a': 333, 'b': 333, 'c': 334});
    expect(r.inputs, {'a': 3333, 'b': 3333, 'c': 3334});
  });

  test('percentages that do not reach 100', () {
    final r = draft(
      method: SplitMethod.percentage,
      inputs: {'a': '50', 'b': '25', 'c': '20'},
    ).compute();
    expect(r.error, contains('100%'));
  });

  test('exact amounts show what is left', () {
    final r = draft(
      method: SplitMethod.exact,
      inputs: {'a': '5', 'b': '3'},
    ).compute();
    expect(r.error, '£2.00 left to assign');
  });

  test('shares', () {
    final r = draft(
      method: SplitMethod.shares,
      inputs: {'a': '1', 'b': '2', 'c': '2'},
    ).compute();
    expect(r.owed, {'a': 200, 'b': 400, 'c': 400});
  });

  test('multiple payers must add up', () {
    expect(
      draft(
        payers: ['a', 'b'],
        payerInputs: {'a': '6', 'b': '3'},
      ).compute().error,
      contains('Payers add up to £9.00'),
    );
    final ok = draft(
      payers: ['a', 'b'],
      payerInputs: {'a': '6', 'b': '4'},
    ).compute();
    expect(ok.paid, {'a': 600, 'b': 400});
  });
}
