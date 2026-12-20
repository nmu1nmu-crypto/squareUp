import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:squared/src/data/local_prefs.dart';
import 'package:squared/src/data/models.dart';
import 'package:squared/src/screens/settle_up_screen.dart';
import 'package:squared_core/squared_core.dart';

import 'free_features_test.dart' show start;

/// Christmas Meal: I paid £100 (Sue and me) and £20 (Sue and me); Manoj
/// paid £30 for three. Simplified, Sue pays me £50 and Manoj £20, so my £10
/// to Manoj doesn't show. Straight from the bills (tests only now), it does.
void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('simplified hides what I owe Manoj; the bills show it', (
    tester,
  ) async {
    SettleUpScreen.tabsFrom = 1;
    addTearDown(() => SettleUpScreen.tabsFrom = 6);
    final repo = await start(tester);
    final id = await repo.createGroup(
      name: 'Christmas Meal',
      kind: GroupKind.friends,
      currency: 'GBP',
    );
    await repo.addMember(id, 'Sue');
    await repo.addMember(id, 'Manoj');
    final g = await repo.loadGroup(id);
    String m(String name) => g.members.firstWhere((x) => x.name == name).id;
    final me = g.members.firstWhere((x) => x.isMe).id;
    Future<void> add(String what, String payer, int amount, List<String> by) =>
        repo.addExpense(
          NewExpense(
            groupId: id,
            description: what,
            currency: 'GBP',
            amountMinor: amount,
            method: SplitMethod.equal,
            categoryId: 'general',
            paid: {payer: amount},
            owed: {for (final p in by) p: amount ~/ by.length},
          ),
        );
    await add('Meal', me, 10000, [m('Sue'), me]);
    await add('Drinks', me, 2000, [m('Sue'), me]);
    await add('Food', m('Manoj'), 3000, [m('Manoj'), m('Sue'), me]);

    GoRouter.of(tester.element(find.byType(Scaffold).first)).go('/settle');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('settle-group-filter')));
    await tester.pumpAndSettle();
    await tester.tap(
      find.widgetWithText(CheckedPopupMenuItem<String>, 'Christmas Meal'),
    );
    await tester.pumpAndSettle();

    // Show calculations: Manoj's £10 from me is crossed out, Sue covers it.
    await tester.tap(find.byKey(const Key('settle-maths')));
    await tester.pumpAndSettle();
    expect(find.byKey(Key('settle-maths-$id')), findsOneWidget);
    expect(find.text('Where everyone stands'.toUpperCase()), findsOneWidget);
    expect(
      find.byKey(Key('settle-maths-bill-$me-${m('Manoj')}')),
      findsOneWidget,
    );
    expect(find.byKey(Key('settle-maths-pay-$me-${m('Manoj')}')), findsNothing);
    expect(
      find.byKey(Key('settle-maths-pay-${m('Sue')}-${m('Manoj')}')),
      findsOneWidget,
    );
    expect(find.text('+£50.00'), findsOneWidget);
    expect(find.text('−£70.00'), findsOneWidget);
    expect(
      (await SharedPreferences.getInstance()).getBool(
        'settle_show_calculations',
      ),
      isTrue,
    );
    await tester.tap(find.byKey(const Key('settle-maths')));
    await tester.pumpAndSettle();
    expect(find.byKey(Key('settle-maths-$id')), findsNothing);

    // Simplified (the default).
    expect(find.text('Sue pays You'), findsOneWidget);
    expect(find.text('£50.00 · Christmas Meal'), findsOneWidget);
    expect(find.text('You pay Manoj'), findsNothing);

    // There's no switch any more: payments are always simplified.
    expect(find.byKey(const Key('settle-simplify')), findsNothing);
    await LocalPrefs.setSimplifyDebts(false);
    addTearDown(() => LocalPrefs.setSimplifyDebts(true));
    repo.refresh();
    await tester.pumpAndSettle();
    expect(find.text('£60.00 · Christmas Meal'), findsOneWidget);
    expect(find.text('You pay Manoj'), findsOneWidget);
    expect(find.text('£10.00 · Christmas Meal'), findsOneWidget);

    // "You owe" keeps just Manoj.
    await tester.tap(find.byKey(const Key('settle-tab-owe')));
    await tester.pumpAndSettle();
    expect(find.text('You pay Manoj'), findsOneWidget);
    expect(find.text('Sue pays You'), findsNothing);

    // Paying Manoj clears that row; Sue still owes me £60.
    await repo.recordPayment(
      groupId: id,
      fromMemberId: me,
      toMemberId: m('Manoj'),
      amount: Money(1000, 'GBP'),
    );
    await tester.pumpAndSettle();
    expect(find.text('You pay Manoj'), findsNothing);
    expect(find.text("You don't owe anyone. Nice."), findsOneWidget);
  });

  testWidgets('Nothing to simplify: calculations skip the repeated lists', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({'settle_show_calculations': true});
    final repo = await start(tester);
    final id = await repo.createGroup(
      name: 'Lunch',
      kind: GroupKind.friends,
      currency: 'GBP',
    );
    await repo.addMember(id, 'Sue');
    final g = await repo.loadGroup(id);
    final me = g.members.firstWhere((x) => x.isMe).id;
    final sue = g.members.firstWhere((x) => x.name == 'Sue').id;
    await repo.addExpense(
      NewExpense(
        groupId: id,
        description: 'Lunch',
        currency: 'GBP',
        amountMinor: 2000,
        method: SplitMethod.equal,
        categoryId: 'general',
        paid: {me: 2000},
        owed: {me: 1000, sue: 1000},
      ),
    );

    GoRouter.of(tester.element(find.byType(Scaffold).first)).go('/settle');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('settle-group-filter')));
    await tester.pumpAndSettle();
    await tester.tap(
      find.widgetWithText(CheckedPopupMenuItem<String>, 'Lunch'),
    );
    await tester.pumpAndSettle();

    // No Simplify switch. Show calculations stays, but the card only shows
    // where everyone stands: the bills would repeat the payment below.
    expect(find.byKey(const Key('settle-simplify')), findsNothing);
    expect(find.byKey(const Key('settle-maths')), findsOneWidget);
    expect(find.byKey(Key('settle-maths-$id')), findsOneWidget);
    expect(find.text('Where everyone stands'.toUpperCase()), findsOneWidget);
    expect(find.text('From the bills'.toUpperCase()), findsNothing);
    expect(find.text('Simplified'.toUpperCase()), findsNothing);
    expect(find.textContaining('Nothing to rebalance'), findsOneWidget);
    expect(find.text('Sue pays You'), findsOneWidget);
  });
}
