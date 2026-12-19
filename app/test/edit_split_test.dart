import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:squared_core/squared_core.dart';

import 'free_features_test.dart' show reveal, start;

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('edit split: drop someone, add a guest, split by %', (
    tester,
  ) async {
    final repo = await start(tester);
    await tester.tap(find.text('Greece Trip'));
    await tester.pumpAndSettle();
    final dinner = find.text('Taverna dinner').first;
    await reveal(tester, dinner);
    await tester.tap(dinner);
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('edit-split')));
    await tester.pumpAndSettle();
    expect(find.text('Edit split'), findsOneWidget);
    expect(find.text('Paid by You'), findsOneWidget);
    // £96 between 4 people.
    expect(find.text('£24.00'), findsNWidgets(4));

    // James didn't come; Priya came instead.
    await tester.tap(find.text('James'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('split-add-someone')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('split-new-name')), 'Priya');
    await tester.tap(find.byKey(const Key('split-new-add')));
    await tester.pumpAndSettle();
    expect(find.text('Priya'), findsOneWidget);
    expect(find.text('£24.00'), findsNWidgets(4));
    expect(find.text('Not in'), findsOneWidget);

    // By %: prefilled from the equal split; make it 40/20/15/25.
    await tester.tap(find.text('By %'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('split-error')), findsNothing);
    await tester.enterText(find.byKey(const Key('split-input-me1')), '40');
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('split-error')), findsOneWidget);
    await tester.enterText(find.byKey(const Key('split-input-tom1')), '20');
    await tester.enterText(find.byKey(const Key('split-input-sarah1')), '15');
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('split-error')), findsNothing);

    await tester.tap(find.byKey(const Key('split-save')));
    await tester.pumpAndSettle();
    expect(find.text('Split updated: 4 people'), findsOneWidget);

    final group = await repo.loadGroup('g-greece');
    final id = group.expenses
        .firstWhere((e) => e.description == 'Taverna dinner')
        .id;
    final split = await repo.loadExpenseSplit('g-greece', id);
    final priya = group.members.firstWhere((m) => m.name == 'Priya').id;
    expect(split.method, SplitMethod.percentage);
    expect(split.owed, {
      'me1': 3840,
      'tom1': 1920,
      'sarah1': 1440,
      priya: 2400,
    });
    expect(split.paid, {'me1': 9600});
    expect(group.balances['GBP']!.values.fold<int>(0, (a, b) => a + b), 0);
  });
}
