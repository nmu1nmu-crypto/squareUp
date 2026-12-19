import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:squared/src/app.dart';
import 'package:squared/src/auth/auth_service.dart';
import 'package:squared/src/data/demo_repository.dart';

import 'free_features_test.dart' show reveal;

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('only the person who added an expense can delete it', () async {
    final repo = DemoRepository();
    var greece = await repo.loadGroup('g-greece');
    String id(String name) =>
        greece.expenses.firstWhere((e) => e.description == name).id;

    // Sample data: Tom's deleted "Beach umbrellas" already counts nowhere.
    expect(
      greece.expenses.map((e) => e.description),
      isNot(contains('Beach umbrellas')),
    );
    expect(greece.deletedExpenses.single.deletedBy, 'Tom');
    expect(greece.balances['GBP']!['me1'], 4800);

    // Tom added the taxi, so I can't delete it.
    expect(
      greece.expenses
          .firstWhere((e) => e.description == 'Airport taxi')
          .addedByMe,
      isFalse,
    );
    await expectLater(
      repo.deleteExpense('g-greece', id('Airport taxi')),
      throwsStateError,
    );

    // I added the dinner: deleting it takes it out of every balance.
    await repo.deleteExpense(
      'g-greece',
      id('Taverna dinner'),
      note: ' Wrong group ',
    );
    greece = await repo.loadGroup('g-greece');
    expect(
      greece.expenses.map((e) => e.description),
      isNot(contains('Taverna dinner')),
    );
    expect(greece.balances['GBP']!['me1'], -2400);
    expect(greece.balances['GBP']!.values.fold<int>(0, (a, b) => a + b), 0);

    // ...but Activity keeps it, marked deleted by me.
    final activity = await repo.loadActivity();
    final dinner = activity.firstWhere((a) => a.title == 'Taverna dinner');
    expect(dinner.isDeleted, isTrue);
    expect(dinner.deletedBy, 'You');
    expect(dinner.deletedNote, 'Wrong group');
    expect(
      activity.firstWhere((a) => a.title == 'Airport taxi').isDeleted,
      isFalse,
    );
  });

  testWidgets(
    'delete from the expense sheet, then see it crossed out in Activity',
    (tester) async {
      tester.view.physicalSize = const Size(1170, 2532);
      tester.view.devicePixelRatio = 3;
      tester.platformDispatcher.localeTestValue = const Locale('en', 'GB');
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearLocaleTestValue);

      await tester.pumpWidget(
        SquaredApp(auth: DemoAuthService(), repository: DemoRepository()),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Try the demo'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Greece Trip'));
      await tester.pumpAndSettle();

      // Someone else's expense: no delete option.
      await tester.scrollUntilVisible(
        find.text('Airport taxi'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('Airport taxi'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('delete-expense')), findsNothing);
      await tester.tapAt(const Offset(20, 20));
      await tester.pumpAndSettle();

      // My expense: delete it.
      await tester.scrollUntilVisible(
        find.text('Taverna dinner'),
        -200,
        scrollable: find.byType(Scrollable).first,
      );
      await reveal(tester, find.text('Taverna dinner'));
      await tester.tap(find.text('Taverna dinner'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('delete-expense')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('delete-expense-note')),
        'Wrong group',
      );
      await tester.tap(find.byKey(const Key('confirm-delete-expense')));
      await tester.pumpAndSettle();
      expect(find.text('Taverna dinner'), findsNothing);

      // Activity: crossed out, with who deleted it on tap.
      await tester.tap(find.text('Activity').last);
      await tester.pumpAndSettle();
      final row = find.byKey(const Key('deleted-Taverna dinner'));
      expect(row, findsOneWidget);
      final title = tester.widget<Text>(
        find.descendant(of: row, matching: find.text('Taverna dinner')),
      );
      expect(title.style?.decoration, TextDecoration.lineThrough);
      expect(find.byKey(const Key('deleted-Beach umbrellas')), findsOneWidget);
      expect(
        find.descendant(
          of: row,
          matching: find.byKey(const Key('deleted-note-icon')),
        ),
        findsOneWidget,
      );
      await tester.tap(row);
      await tester.pumpAndSettle();
      expect(find.textContaining('Deleted by you'), findsOneWidget);
      expect(find.text('Wrong group'), findsOneWidget);
    },
  );

  test('no note, no note icon', () async {
    final repo = DemoRepository();
    final greece = await repo.loadGroup('g-greece');
    final dinner = greece.expenses.firstWhere(
      (e) => e.description == 'Taverna dinner',
    );
    await repo.deleteExpense('g-greece', dinner.id, note: '   ');
    final a = (await repo.loadActivity()).firstWhere(
      (a) => a.title == 'Taverna dinner',
    );
    expect(a.isDeleted, isTrue);
    expect(a.deletedNote, isNull);
  });
}
