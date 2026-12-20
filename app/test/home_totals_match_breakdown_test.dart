import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:squared/src/data/local_prefs.dart';
import 'package:squared/src/data/models.dart';
import 'package:squared/src/data/repository.dart';
import 'package:squared/src/screens/home_screen.dart';
import 'package:squared_core/squared_core.dart';

import 'free_features_test.dart' show start;

/// With Simplify payments off I can owe one person in a group where I'm
/// owed more overall. Home's "You owe" card used the group's net (nothing
/// owed) while its window listed the £10 to Manoj, so the card said £0.00.
/// Each card must add up to the rows its window lists.
void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    LocalPrefs.setSimplifyDebts(false);
  });
  tearDown(() => LocalPrefs.setSimplifyDebts(true));

  testWidgets('Home cards add up to their breakdown rows', (tester) async {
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
    await tester.pumpAndSettle();

    final view = await repo.loadSettleView();
    expect(view.simplify, isFalse);
    final payments = PendingPayment.mine(await repo.loadAllGroups(), view);
    expect(payments.any((p) => p.from.isMe && p.to.name == 'Manoj'), isTrue);
    int sum(bool owed) => [
      for (final p in payments)
        if (owed ? p.to.isMe : p.from.isMe) p.amount.minor,
    ].fold(0, (a, b) => a + b);

    Money card(String label) => tester
        .widget<TotalCard>(
          find.byWidgetPredicate((w) => w is TotalCard && w.label == label),
        )
        .amount;
    expect(card('You owe').minor, sum(false));
    expect(card('You owe').minor, greaterThanOrEqualTo(1000));
    expect(card('You are owed').minor, sum(true));
  });

  test('fromPayments keeps the settle currency first', () {
    expect(OverallBalance.fromPayments(const [], 'GBP'), isEmpty);
  });
}
