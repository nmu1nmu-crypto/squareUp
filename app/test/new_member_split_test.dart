import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:squared/src/data/demo_repository.dart';
import 'package:squared/src/data/local_prefs.dart';
import 'package:squared/src/data/models.dart';
import 'package:squared/src/screens/split_draft.dart';
import 'package:squared_core/squared_core.dart';

import 'free_features_test.dart' show start;

/// Adding someone to a group must only change the expenses added after they
/// join, and every split method must share those out correctly.
void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  const greece = 'g-greece';

  Future<(GroupDetail, String)> withNewMember(DemoRepository repo) async {
    await repo.addMember(greece, 'Sam');
    final g = await repo.loadGroup(greece);
    return (g, g.members.last.id);
  }

  int sum(Map<String, int> m) => m.values.fold(0, (a, b) => a + b);

  /// Group balances in its own currency.
  Future<Map<String, int>> balances(DemoRepository repo) async {
    final g = await repo.loadGroup(greece);
    return {...?g.balances[g.defaultCurrency]};
  }

  /// What each person was charged since [before], when I paid it all.
  Future<Map<String, int>> chargedSince(
    DemoRepository repo,
    Map<String, int> before,
  ) async {
    final now = await balances(repo);
    return {
      for (final id in now.keys)
        if ((before[id] ?? 0) - now[id]! case final c when c > 0) id: c,
    };
  }

  /// Saves [r] in the group the same way the Add Expense screen does.
  Future<void> save(DemoRepository repo, GroupDetail g, SplitResult r) =>
      repo.addExpense(
        NewExpense(
          groupId: g.summary.id,
          description: 'Dinner',
          currency: g.defaultCurrency,
          amountMinor: r.total,
          method: SplitMethod.equal,
          categoryId: 'general',
          paid: r.paid,
          owed: r.owed,
          inputs: r.inputs,
        ),
      );

  group('a new member', () {
    test('does not change what anyone owes for earlier expenses', () async {
      final repo = DemoRepository();
      final before = await repo.loadGroup(greece);
      final (after, sam) = await withNewMember(repo);

      expect(after.members, hasLength(before.members.length + 1));
      expect(after.expenses.length, before.expenses.length);
      for (final (i, e) in after.expenses.indexed) {
        expect(e.peopleCount, before.expenses[i].peopleCount);
        expect(e.myShare, before.expenses[i].myShare);
      }
      expect(after.balances, before.balances);
      for (final byMember in after.balances.values) {
        expect(byMember[sam] ?? 0, 0);
        expect(sum(byMember), 0);
      }
    });

    test('is included in an equal split by default', () async {
      final repo = DemoRepository();
      final (g, sam) = await withNewMember(repo);
      final everyone = [for (final m in g.members) m.id];
      final r = SplitDraft(
        currency: g.defaultCurrency,
        participants: everyone,
        payers: [g.me!.id],
        amountText: '100',
      ).compute();

      expect(r.isValid, isTrue);
      expect(r.owed.keys, everyone);
      expect(r.owed.values.toSet(), {2000}); // €100 / 5
      expect(sum(r.owed), 10000);

      final before = (await repo.loadGroup(greece))
          .balances[g.defaultCurrency]!;
      await save(repo, g, r);
      final now = (await repo.loadGroup(greece)).balances[g.defaultCurrency]!;
      expect(now[sam], -2000);
      expect(now[g.me!.id], before[g.me!.id]! + 8000);
      expect(sum(now), 0);
    });

    test('equal split with odd pennies still adds up', () async {
      final (g, _) = await withNewMember(DemoRepository());
      final r = SplitDraft(
        currency: g.defaultCurrency,
        participants: [for (final m in g.members) m.id],
        payers: [g.me!.id],
        amountText: '10.03',
      ).compute();
      // 1003 / 5 = 200.6: three people pay 201, two pay 200.
      expect(r.owed.values.toList()..sort(), [200, 200, 201, 201, 201]);
      expect(sum(r.owed), 1003);
    });

    test('ticking only some people splits between just them', () async {
      final (g, sam) = await withNewMember(DemoRepository());
      final me = g.me!.id;

      final withSam = SplitDraft(
        currency: g.defaultCurrency,
        participants: [me, sam],
        payers: [me],
        amountText: '30',
      ).compute();
      expect(withSam.owed, {me: 1500, sam: 1500});

      final withoutSam = SplitDraft(
        currency: g.defaultCurrency,
        participants: [
          for (final m in g.members)
            if (m.id != sam) m.id,
        ],
        payers: [sam],
        amountText: '30',
      ).compute();
      expect(withoutSam.owed.containsKey(sam), isFalse);
      expect(withoutSam.owed.values.toSet(), {750});
      expect(withoutSam.paid, {sam: 3000});
    });

    test(
      'percentages need a value for the new member and add to 100',
      () async {
        final (g, sam) = await withNewMember(DemoRepository());
        final ids = [for (final m in g.members) m.id];
        SplitResult pct(Map<String, String> inputs) => SplitDraft(
          currency: g.defaultCurrency,
          participants: ids,
          payers: [g.me!.id],
          amountText: '200',
          method: SplitMethod.percentage,
          inputs: inputs,
        ).compute();

        // The old four-way 25% each, with nothing for Sam yet.
        final old = {
          for (final id in ids)
            if (id != sam) id: '25',
        };
        expect(pct(old).error, 'Fill in a value for everyone');
        expect(pct({...old, sam: '10'}).error, contains('100%'));

        final r = pct({for (final id in ids) id: id == sam ? '20' : '20'});
        expect(r.owed.values.toSet(), {4000});
        expect(r.inputs[sam], 2000); // basis points

        final uneven = pct({
          for (final (i, id) in ids.indexed)
            id: ['40', '15', '15', '15', '15'][i],
        });
        expect(uneven.owed[ids.first], 8000);
        expect(uneven.owed[sam], 3000);
        expect(sum(uneven.owed), 20000);
      },
    );

    test('exact amounts include the new member', () async {
      final (g, sam) = await withNewMember(DemoRepository());
      final ids = [for (final m in g.members) m.id];
      SplitResult exact(Map<String, String> inputs) => SplitDraft(
        currency: g.defaultCurrency,
        participants: ids,
        payers: [g.me!.id],
        amountText: '50',
        method: SplitMethod.exact,
        inputs: inputs,
      ).compute();

      final r = exact({
        for (final (i, id) in ids.indexed) id: ['10', '5', '5', '10', '20'][i],
      });
      expect(r.owed[sam], 2000);
      expect(sum(r.owed), 5000);
      expect(
        exact({
          for (final id in ids)
            if (id != sam) id: '10',
        }).error,
        '£10.00 left to assign',
      );
    });

    test('shares include the new member', () async {
      final (g, sam) = await withNewMember(DemoRepository());
      final ids = [for (final m in g.members) m.id];
      final r = SplitDraft(
        currency: g.defaultCurrency,
        participants: ids,
        payers: [g.me!.id],
        amountText: '60',
        method: SplitMethod.shares,
        inputs: {for (final id in ids) id: id == sam ? '2' : '1'},
      ).compute();
      expect(r.owed[sam], 2000); // 2 of 6 shares
      expect(r.owed.values.where((v) => v == 1000), hasLength(4));
    });
  });

  group('Add Expense after someone joins', () {
    Future<void> openAdd(WidgetTester tester) async {
      await tester.tap(find.byKey(const Key('nav-add')));
      await tester.pumpAndSettle();
    }

    testWidgets('equal split picks everyone, the new member too', (
      tester,
    ) async {
      final repo = await start(tester);
      final (_, sam) = await withNewMember(repo);
      final before = await balances(repo);
      await openAdd(tester);
      expect(find.text('All 5 members'), findsOneWidget);

      await tester.enterText(find.byKey(const Key('description')), 'Taxi');
      await tester.enterText(find.byKey(const Key('amount')), '25');
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('save')));
      await tester.pumpAndSettle();

      final taxi = (await repo.loadGroup(greece)).expenses
          .firstWhere((e) => e.description == 'Taxi');
      expect(taxi.peopleCount, 5);
      final charged = await chargedSince(repo, before);
      // I paid the €25 and my own €5 share is not a debt, so four people owe.
      expect(charged, hasLength(4));
      expect(charged[sam], 500);
    });

    testWidgets('a remembered "some people" split now includes them', (
      tester,
    ) async {
      final repo = await start(tester);
      final g = await repo.loadGroup(greece);
      final ids = [for (final m in g.members) m.id];
      // Saved when the group had four people: Sarah was left out on purpose.
      await LocalPrefs.setDefaultSplit(
        greece,
        DefaultSplit(
          method: SplitMethod.equal,
          participants: ids.take(3).toList(),
          members: ids,
        ),
      );
      final (_, sam) = await withNewMember(repo);
      final before = await balances(repo);
      await openAdd(tester);

      // Alex, Tom, James and Sam. Sarah stays out.
      expect(find.text('4 of 5 members'), findsOneWidget);
      await tester.enterText(find.byKey(const Key('description')), 'Taxi');
      await tester.enterText(find.byKey(const Key('amount')), '20');
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('save')));
      await tester.pumpAndSettle();

      final taxi = (await repo.loadGroup(greece)).expenses
          .firstWhere((e) => e.description == 'Taxi');
      expect(taxi.peopleCount, 4);
      // Tom, James and Sam owe me €5 each; Sarah is untouched.
      expect(await chargedSince(repo, before), {
        ids[1]: 500,
        ids[2]: 500,
        sam: 500,
      });
    });

    testWidgets('a remembered % split asks for the new member\'s share', (
      tester,
    ) async {
      final repo = await start(tester);
      final g = await repo.loadGroup(greece);
      final ids = [for (final m in g.members) m.id];
      await LocalPrefs.setDefaultSplit(
        greece,
        DefaultSplit(
          method: SplitMethod.percentage,
          participants: ids,
          inputs: {for (final id in ids) id: '25'},
          members: ids,
        ),
      );
      final (_, sam) = await withNewMember(repo);
      final before = await balances(repo);
      await openAdd(tester);

      expect(find.text('All 5 members'), findsOneWidget);
      await tester.enterText(find.byKey(const Key('description')), 'Villa');
      await tester.enterText(find.byKey(const Key('amount')), '100');
      await tester.pumpAndSettle();
      expect(
        find.text(
          'Sam joined since this split was saved. '
          'Add their share and check everyone still adds up.',
        ),
        findsOneWidget,
      );

      // 20% each, Sam included.
      await tester.drag(find.byType(ListView), const Offset(0, -300));
      await tester.pumpAndSettle();
      expect(find.text('Fill in a value for everyone'), findsOneWidget);
      final fields = find.descendant(
        of: find.byType(ListView),
        matching: find.widgetWithText(TextFormField, '%'),
      );
      expect(fields, findsNWidgets(5));
      for (var i = 0; i < 5; i++) {
        await tester.enterText(fields.at(i), '20');
      }
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('newcomer-note')), findsNothing);
      await tester.tap(find.byKey(const Key('save')));
      await tester.pumpAndSettle();

      final charged = await chargedSince(repo, before);
      expect(charged, hasLength(4));
      expect(charged.values.toSet(), {2000});
      expect(charged[sam], 2000);

      final saved = await LocalPrefs.defaultSplit(greece);
      expect(saved?.members, [...ids, sam]);
      expect(saved?.newcomers([...ids, sam]), isEmpty);
    });
  });
}
