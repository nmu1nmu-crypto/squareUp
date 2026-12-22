import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:squared/src/data/demo_repository.dart';
import 'package:squared/src/data/models.dart';
import 'package:squared_core/squared_core.dart';

import 'free_features_test.dart' show start;

/// A settled group with nobody else on squareUp365 in it: I paid for myself.
Future<String> soloSettledGroup(DemoRepository repo) async {
  final id = await repo.createGroup(
    name: 'Solo Trip',
    kind: GroupKind.other,
    currency: 'GBP',
  );
  final me = (await repo.loadGroup(id)).me!.id;
  await repo.addExpense(
    NewExpense(
      groupId: id,
      description: 'Museum tickets',
      currency: 'GBP',
      amountMinor: 1500,
      method: SplitMethod.equal,
      categoryId: 'general',
      paid: {me: 1500},
      owed: {me: 1500},
    ),
  );
  return id;
}

Future<void> showButton(WidgetTester tester) async {
  await tester.scrollUntilVisible(find.byKey(const Key('settled-apply')), 200);
  await tester.ensureVisible(find.byKey(const Key('settled-apply')));
  await tester.pumpAndSettle();
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  homeArchiveTests();

  testWidgets('Profile archives every settled group and hides it everywhere', (
    tester,
  ) async {
    final repo = await start(tester);
    expect(
      (await repo.loadActivity()).any((a) => a.groupId == 'g-party'),
      isTrue,
    );

    await tester.tap(find.text('Profile'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.byKey(const Key('settled-groups')),
      200,
    );
    await tester.ensureVisible(find.byKey(const Key('settled-groups')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('settled-groups')));
    await tester.pumpAndSettle();

    // Only the settled group is listed; groups that still owe money aren't.
    expect(find.byKey(const Key('settled-g-party')), findsOneWidget);
    expect(find.text('Golf Weekend'), findsNothing);
    expect(find.text('Archive 1 group'), findsOneWidget);

    await showButton(tester);
    await tester.tap(find.byKey(const Key('settled-apply')));
    await tester.pumpAndSettle();
    expect(find.text('1 group archived'), findsOneWidget);
    expect(find.text('All your settled groups are archived.'), findsOneWidget);
    expect(find.byKey(const Key('archived-g-party')), findsOneWidget);

    // Hidden from Activity (and so Search), the bell and Spending's groups.
    expect(
      (await repo.loadActivity()).any((a) => a.groupId == 'g-party'),
      isFalse,
    );
    expect(
      (await repo.loadNotifications()).any((n) => n.groupId == 'g-party'),
      isFalse,
    );
    final party = (await repo.loadGroups()).firstWhere(
      (g) => g.id == 'g-party',
    );
    expect(party.archived && party.hidden, isTrue);

    // Gone from Home, and the Groups tab only shows it under Archived.
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Home').last);
    await tester.pumpAndSettle();
    expect(find.text('Christmas Party'), findsNothing);
    await tester.tap(find.text('Groups').last);
    await tester.pumpAndSettle();
    expect(find.text('Christmas Party'), findsNothing);
  });

  testWidgets('delete permanently removes my own settled groups only', (
    tester,
  ) async {
    final repo = await start(tester);
    final solo = await soloSettledGroup(repo);

    await tester.tap(find.text('Profile'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.byKey(const Key('settled-groups')),
      200,
    );
    await tester.ensureVisible(find.byKey(const Key('settled-groups')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('settled-groups')));
    await tester.pumpAndSettle();
    expect(find.text('Solo Trip'), findsOneWidget);
    await showButton(tester);
    expect(find.text('Archive 2 groups'), findsOneWidget);

    await tester.tap(find.byKey(const Key('settled-mode-delete')));
    await tester.pumpAndSettle();
    await showButton(tester);
    expect(find.text('Delete 2 groups'), findsOneWidget);
    // Christmas Party has Priya in it, who is on squareUp365.
    expect(find.byKey(const Key('settled-shared-note')), findsOneWidget);

    await showButton(tester);
    await tester.tap(find.byKey(const Key('settled-apply')));
    await tester.pumpAndSettle();
    // Nothing happens until it's confirmed.
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect((await repo.loadGroups()).any((g) => g.id == solo), isTrue);

    await showButton(tester);
    await tester.tap(find.byKey(const Key('settled-apply')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('confirm-delete-settled')));
    await tester.pumpAndSettle();
    expect(find.text('1 group deleted, 1 group archived'), findsOneWidget);

    final groups = await repo.loadGroups();
    expect(groups.any((g) => g.id == solo), isFalse);
    expect(groups.firstWhere((g) => g.id == 'g-party').archived, isTrue);
    expect(
      (await repo.loadActivity()).any((a) => a.title == 'Museum tickets'),
      isFalse,
    );
  });

  testWidgets('a new expense brings an archived group back', (tester) async {
    final repo = await start(tester);
    final solo = await soloSettledGroup(repo);
    await repo.clearSettledGroups(delete: false);
    expect((await repo.loadActivity()).any((a) => a.groupId == solo), isFalse);

    final me = (await repo.loadGroup(solo)).me!.id;
    await repo.addMember(solo, 'Sam');
    final sam = (await repo.loadGroup(solo)).members
        .firstWhere((m) => m.name == 'Sam');
    await repo.addExpense(
      NewExpense(
        groupId: solo,
        description: 'Lunch',
        currency: 'GBP',
        amountMinor: 2000,
        method: SplitMethod.equal,
        categoryId: 'food',
        paid: {me: 2000},
        owed: {me: 1000, sam.id: 1000},
      ),
    );
    expect((await repo.loadActivity()).any((a) => a.groupId == solo), isTrue);
  });

  testWidgets('each archived group has Unarchive and a bin, with confirm', (
    tester,
  ) async {
    final repo = await start(tester);
    final solo = await soloSettledGroup(repo);
    await repo.clearSettledGroups(delete: false);

    await tester.tap(find.text('Profile'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.byKey(const Key('settled-groups')),
      200,
    );
    await tester.ensureVisible(find.byKey(const Key('settled-groups')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('settled-groups')));
    await tester.pumpAndSettle();

    // The old bulk buttons are gone.
    expect(find.byKey(const Key('unarchive-all')), findsNothing);
    expect(find.byKey(const Key('unarchive-selected')), findsNothing);

    Future<void> tapKey(String key) async {
      final f = find.byKey(Key(key));
      await tester.scrollUntilVisible(f, 200);
      await tester.ensureVisible(f);
      await tester.pumpAndSettle();
      await tester.tap(f);
      await tester.pumpAndSettle();
    }

    // Christmas Party has Priya (on squareUp365) in it: no bin.
    await tester.scrollUntilVisible(
      find.byKey(const Key('archived-g-party')),
      200,
    );
    expect(find.byKey(const Key('delete-g-party')), findsNothing);

    // Unarchive: Cancel does nothing, Confirm brings it back.
    await tapKey('unarchive-g-party');
    expect(find.text('Unarchive Christmas Party?'), findsOneWidget);
    await tester.tap(find.byKey(const Key('confirm-cancel')));
    await tester.pumpAndSettle();
    expect(
      (await repo.loadActivity()).any((a) => a.groupId == 'g-party'),
      isFalse,
    );
    await tapKey('unarchive-g-party');
    await tester.tap(find.byKey(const Key('confirm-ok')));
    await tester.pumpAndSettle();
    expect(
      (await repo.loadActivity()).any((a) => a.groupId == 'g-party'),
      isTrue,
    );

    // Bin: Cancel keeps it, Confirm deletes it for good.
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    await tapKey('delete-$solo');
    expect(find.text('Delete Solo Trip permanently?'), findsOneWidget);
    await tester.tap(find.byKey(const Key('confirm-cancel')));
    await tester.pumpAndSettle();
    expect((await repo.loadGroups()).any((g) => g.id == solo), isTrue);
    await tapKey('delete-$solo');
    await tester.tap(find.byKey(const Key('confirm-ok')));
    await tester.pumpAndSettle();
    expect((await repo.loadGroups()).any((g) => g.id == solo), isFalse);
    expect(find.text('Solo Trip deleted'), findsOneWidget);
    expect(find.byKey(const Key('no-archived-groups')), findsOneWidget);
  });

  testWidgets("a group someone else made can be left, not deleted", (
    tester,
  ) async {
    final repo = await start(tester);
    await repo.clearSettledGroups(delete: false);

    await tester.tap(find.text('Profile'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.byKey(const Key('settled-groups')),
      200,
    );
    await tester.ensureVisible(find.byKey(const Key('settled-groups')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('settled-groups')));
    await tester.pumpAndSettle();

    Future<void> tapKey(String key) async {
      final f = find.byKey(Key(key));
      await tester.scrollUntilVisible(f, 200);
      await tester.ensureVisible(f);
      await tester.pumpAndSettle();
      await tester.tap(f);
      await tester.pumpAndSettle();
    }

    // Priya made Christmas Party: no bin, a Leave button instead.
    await tester.scrollUntilVisible(
      find.byKey(const Key('archived-g-party')),
      200,
    );
    expect(find.byKey(const Key('delete-g-party')), findsNothing);
    expect(find.byKey(const Key('leave-g-party')), findsOneWidget);

    await tapKey('leave-g-party');
    expect(find.text('Leave Christmas Party?'), findsOneWidget);
    await tester.tap(find.byKey(const Key('confirm-cancel')));
    await tester.pumpAndSettle();
    expect((await repo.loadGroups()).any((g) => g.id == 'g-party'), isTrue);

    await tapKey('leave-g-party');
    await tester.tap(find.byKey(const Key('confirm-ok')));
    await tester.pumpAndSettle();
    expect((await repo.loadGroups()).any((g) => g.id == 'g-party'), isFalse);
    expect(find.text('You left Christmas Party'), findsOneWidget);
    expect(find.byKey(const Key('archived-g-party')), findsNothing);
  });

  testWidgets("I'm square but others still owe: shows what's outstanding", (
    tester,
  ) async {
    final repo = await start(tester);
    final id = await repo.createGroup(
      name: 'Lads Trip',
      kind: GroupKind.friends,
      currency: 'GBP',
    );
    await repo.addMember(id, 'Manoj');
    await repo.addMember(id, 'Sabu');
    final g = await repo.loadGroup(id);
    final manoj = g.members.firstWhere((m) => m.name == 'Manoj').id;
    final sabu = g.members.firstWhere((m) => m.name == 'Sabu').id;
    await repo.addExpense(
      NewExpense(
        groupId: id,
        description: 'Taxi',
        currency: 'GBP',
        amountMinor: 3000,
        method: SplitMethod.equal,
        categoryId: 'transport',
        paid: {manoj: 3000},
        owed: {manoj: 1500, sabu: 1500},
      ),
    );
    await tester.tap(find.text('Groups').last);
    await tester.pumpAndSettle();
    final card = find.text('Lads Trip');
    await tester.scrollUntilVisible(card, 200);
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('you-settled-pill')), findsOneWidget);
    expect(find.byKey(const Key('still-outstanding')), findsOneWidget);
    expect(
      find.text('Sabu owes Manoj £15.00', findRichText: true),
      findsOneWidget,
    );
    // Not everyone has paid, so it can't be archived yet (only pinned).
    expect(
      tester
          .widget<Dismissible>(
            find.ancestor(of: card, matching: find.byType(Dismissible)).first,
          )
          .direction,
      DismissDirection.startToEnd,
    );
    expect(
      (await repo.settledGroups()).any((s) => s.summary.id == id),
      isFalse,
    );
  });
}

void homeArchiveTests() {
  testWidgets('Home: swipe a settled group left to archive, then unarchive', (
    tester,
  ) async {
    final repo = await start(tester);
    final party = find.text('Christmas Party');

    // Home lists newest groups first, up to four; make room by checking the
    // party card shows with its hint.
    await tester.scrollUntilVisible(party, 200);
    await tester.pumpAndSettle();
    final card = find.ancestor(of: party, matching: find.byType(Dismissible));
    expect(card, findsOneWidget);
    expect(
      find.descendant(
        of: card,
        matching: find.text('Swipe left to archive this group'),
      ),
      findsOneWidget,
    );
    // Groups that still owe only swipe right on Home (to pin).
    expect(
      tester
          .widget<Dismissible>(
            find
                .ancestor(
                  of: find.text('Golf Weekend'),
                  matching: find.byType(Dismissible),
                )
                .first,
          )
          .direction,
      DismissDirection.startToEnd,
    );

    await tester.drag(party, const Offset(-500, 0));
    await tester.pumpAndSettle();
    expect(party, findsNothing);
    expect(
      (await repo.loadGroups()).firstWhere((g) => g.id == 'g-party').archived,
      isTrue,
    );

    // The group and its expenses are gone from every list.
    final activity = await repo.loadActivity();
    expect(activity.any((a) => a.groupId == 'g-party'), isFalse);
    expect(activity.any((a) => a.title == 'Party food'), isFalse);
    await tester.tap(find.text('Groups').last);
    await tester.pumpAndSettle();
    expect(party, findsNothing);
    await tester.tap(find.text('Activity').last);
    await tester.pumpAndSettle();
    expect(find.text('Party food'), findsNothing);

    // Unarchive from Groups → Archived groups brings both back.
    await tester.tap(find.text('Groups').last);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.byKey(const Key('group-filter')),
      -200,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('group-filter')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Archived groups'));
    await tester.pumpAndSettle();
    await tester.drag(party, const Offset(-500, 0));
    await tester.pumpAndSettle();
    expect(
      (await repo.loadGroups()).firstWhere((g) => g.id == 'g-party').archived,
      isFalse,
    );
    expect(
      (await repo.loadActivity()).any((a) => a.title == 'Party food'),
      isTrue,
    );
    await tester.tap(find.text('Home').last);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(party, 200);
    expect(party, findsOneWidget);
  });
}
