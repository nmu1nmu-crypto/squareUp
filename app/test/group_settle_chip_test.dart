import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:squared/src/data/models.dart';
import 'package:squared_core/squared_core.dart';

import 'free_features_test.dart' show start;

/// A group where I'm square but others still owe each other, with a long
/// list of expenses so the Settle up section is far down the page.
void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('I am square but others owe: badge says so, pill scrolls', (
    tester,
  ) async {
    final repo = await start(tester);
    final id = await repo.createGroup(
      name: 'Lads Trip',
      kind: GroupKind.trip,
      currency: 'GBP',
    );
    await repo.addMember(id, 'Tom');
    await repo.addMember(id, 'James');
    final g = await repo.loadGroup(id);
    String m(String name) => g.members.firstWhere((x) => x.name == name).id;
    final me = g.members.firstWhere((x) => x.isMe).id;

    // Tom pays £30 for three; I pay Tom back my £10. James still owes Tom.
    await repo.addExpense(
      NewExpense(
        groupId: id,
        description: 'Taxi',
        currency: 'GBP',
        amountMinor: 3000,
        method: SplitMethod.equal,
        categoryId: 'transport',
        paid: {m('Tom'): 3000},
        owed: {me: 1000, m('Tom'): 1000, m('James'): 1000},
      ),
    );
    for (var i = 0; i < 12; i++) {
      await repo.addExpense(
        NewExpense(
          groupId: id,
          description: 'Snack $i',
          currency: 'GBP',
          amountMinor: 100,
          method: SplitMethod.equal,
          categoryId: 'general',
          paid: {m('Tom'): 100},
          owed: {m('Tom'): 100},
        ),
      );
    }
    await repo.recordPayment(
      groupId: id,
      fromMemberId: me,
      toMemberId: m('Tom'),
      amount: Money(1000, 'GBP'),
    );

    await tester.tap(find.text('Groups').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Lads Trip'));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('badge-you-settled')), findsOneWidget);
    expect(find.text('All settled up'), findsNothing);

    await tester.tap(find.byKey(const Key('chip-settle')));
    await tester.pumpAndSettle();
    expect(find.text('Everyone in this group is square.'), findsNothing);
    expect(find.text('James owes Tom').hitTestable(), findsOneWidget);
  });
}
