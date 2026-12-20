import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:squared/src/data/repository.dart';
import 'package:squared/src/screens/settle_up_screen.dart';

import 'free_features_test.dart' show start;

/// Demo data: James owes me £14.67 in Greece Trip and I owe James £22.00 in
/// Golf Weekend, so across groups I pay James £7.33.
void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<void> openSettleUp(WidgetTester tester) async {
    GoRouter.of(tester.element(find.byType(Scaffold).first)).go('/settle');
    await tester.pumpAndSettle();
  }

  testWidgets('settle across groups nets James into one payment', (
    tester,
  ) async {
    final repo = await start(tester);
    await openSettleUp(tester);

    // Off: one row per group.
    expect(find.text('James pays You'), findsOneWidget);
    expect(find.text('You pay James'), findsOneWidget);
    expect(
      find.textContaining('You and James owe each other in '),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const Key('settle-across')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('settle-combined-james')), findsOneWidget);
    expect(find.text('James pays You'), findsNothing);
    expect(find.text('£7.33 · 2 groups'), findsOneWidget);
    expect(find.text('Greece Trip: owes you £14.67'), findsOneWidget);
    expect(find.text('Golf Weekend: you owe £22.00'), findsOneWidget);
    // Placeholders and one-group people stay as they were.
    expect(find.text('Priya pays You'), findsOneWidget);
    // Remembered on this phone.
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool('settle_across_groups'), isTrue);

    // Pay the net and record it: both groups square up with James.
    await tester.tap(find.byKey(const Key('settle-combined-button-james')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('settle-legs')), findsOneWidget);
    expect(
      tester.widget<Text>(find.byKey(const Key('settle-amount'))).data,
      '£7.33',
    );
    await tester.tap(find.byKey(const Key('settle-other-way')));
    await tester.pumpAndSettle();
    final field = tester.widget<TextField>(
      find.byKey(const Key('record-amount')),
    );
    expect(field.readOnly, isTrue);
    await tester.tap(find.byKey(const Key('record-submit')));
    await tester.pumpAndSettle();
    expect(find.textContaining('squaring 2 groups'), findsOneWidget);

    final left = PendingPayment.mine(
      await repo.loadAllGroups(),
      await repo.loadSettleView(),
    );
    expect(
      left.where((p) => p.from.name == 'James' || p.to.name == 'James'),
      isEmpty,
    );
    expect(find.byKey(const Key('settle-combined-james')), findsNothing);
    // Nobody left in two groups, so the switch hides.
    expect(find.byKey(const Key('settle-across')), findsNothing);
    expect(find.byKey(const Key('settle-simplify')), findsOneWidget);
  });

  testWidgets('search and group filter narrow the list', (tester) async {
    await start(tester);
    await openSettleUp(tester);

    await tester.tap(find.byKey(const Key('settle-search')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('settle-search-field')),
      'house',
    );
    await tester.pumpAndSettle();
    expect(find.text('Priya pays You'), findsOneWidget);
    expect(find.text('Sam pays You'), findsOneWidget);
    expect(find.text('You pay James'), findsNothing);

    await tester.enterText(
      find.byKey(const Key('settle-search-field')),
      'james',
    );
    await tester.pumpAndSettle();
    expect(find.text('James pays You'), findsOneWidget);
    expect(find.text('You pay James'), findsOneWidget);
    expect(find.text('Priya pays You'), findsNothing);

    // Close search, then pick one group.
    await tester.tap(find.byKey(const Key('settle-search')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('settle-group-filter')));
    await tester.pumpAndSettle();
    await tester.tap(
      find.widgetWithText(CheckedPopupMenuItem<String>, 'Golf Weekend'),
    );
    await tester.pumpAndSettle();
    expect(find.text('You pay James'), findsOneWidget);
    expect(find.text('James pays You'), findsNothing);
    // Netting needs every group, so the switch hides.
    expect(find.byKey(const Key('settle-across')), findsNothing);
  });

  testWidgets('short lists have no You owe / Owed to you tabs', (tester) async {
    SettleUpScreen.tabsFrom = 100;
    addTearDown(() => SettleUpScreen.tabsFrom = 6);
    await start(tester);
    await openSettleUp(tester);
    expect(find.byKey(const Key('settle-tab-owe')), findsNothing);
    expect(find.byKey(const Key('settle-tab-owed')), findsNothing);
    expect(find.text('Everyone'), findsNothing);
  });

  testWidgets('"You owe" shows only what I pay', (tester) async {
    SettleUpScreen.tabsFrom = 1;
    addTearDown(() => SettleUpScreen.tabsFrom = 6);
    await start(tester);
    await openSettleUp(tester);

    await tester.tap(find.byKey(const Key('settle-tab-owe')));
    await tester.pumpAndSettle();
    expect(find.text('You pay James'), findsOneWidget);
    expect(find.text('James pays You'), findsNothing);
    expect(find.text('Priya pays You'), findsNothing);

    await tester.tap(find.byKey(const Key('settle-tab-owed')));
    await tester.pumpAndSettle();
    expect(find.text('You pay James'), findsNothing);
    expect(find.text('James pays You'), findsOneWidget);
    expect(find.text('Priya pays You'), findsOneWidget);

    // Tapping the picked tab again shows everyone.
    await tester.tap(find.byKey(const Key('settle-tab-owed')));
    await tester.pumpAndSettle();
    expect(find.text('You pay James'), findsOneWidget);
    expect(find.text('James pays You'), findsOneWidget);
  });
}
