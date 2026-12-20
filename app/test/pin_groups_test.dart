import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:squared/src/data/local_prefs.dart';
import 'package:squared/src/data/models.dart';
import 'package:squared/src/data/repository.dart';
import 'package:squared/src/screens/home_screen.dart' show pinHintGroup;
import 'package:squared_core/squared_core.dart';

import 'free_features_test.dart' show start;

/// Home and Groups: pinned groups first, in the order I dragged them into,
/// then everything else by latest expense or payment.
void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('pinnedAfterMove', () {
    // On screen: a and b are pinned, c and d follow activity.
    const shown = ['a', 'b', 'c', 'd'];
    const pinned = ['a', 'b'];

    test('reorders pinned groups', () {
      expect(pinnedAfterMove(pinned, shown, from: 1, to: 0), ['b', 'a']);
    });

    test('dragging an unpinned group up among the pinned pins it there', () {
      expect(pinnedAfterMove(pinned, shown, from: 3, to: 0), ['d', 'a', 'b']);
      expect(pinnedAfterMove(pinned, shown, from: 3, to: 1), ['a', 'd', 'b']);
    });

    test('dropped just under the pinned ones, it is pinned last', () {
      expect(pinnedAfterMove(pinned, shown, from: 3, to: 2), ['a', 'b', 'd']);
    });

    test('moving among unpinned groups changes nothing', () {
      expect(pinnedAfterMove(pinned, shown, from: 2, to: 3), isNull);
    });

    test('dragging a pinned group down among the others unpins it', () {
      expect(pinnedAfterMove(pinned, shown, from: 0, to: 3), ['b']);
    });

    test('with nothing pinned, dropping at the top pins it', () {
      expect(pinnedAfterMove(const [], shown, from: 2, to: 0), ['c']);
    });

    test('pinned groups hidden by a filter keep their place', () {
      // x is pinned but filtered out; b is dropped above a.
      expect(
        pinnedAfterMove(['x', 'a', 'b'], ['a', 'b', 'c'], from: 1, to: 0),
        ['x', 'b', 'a'],
      );
    });
  });

  testWidgets('a new expense moves its group to the top of both lists', (
    tester,
  ) async {
    final repo = await start(tester);
    final before = orderGroups(await repo.loadAllGroups(), const []);
    final last = before.last.summary;
    expect(before.first.summary.id, isNot(last.id));

    final g = await repo.loadGroup(last.id);
    final me = g.me!.id;
    await repo.addExpense(
      NewExpense(
        groupId: last.id,
        description: 'Coffee',
        currency: 'GBP',
        amountMinor: 300,
        method: SplitMethod.equal,
        categoryId: 'general',
        paid: {me: 300},
        owed: {me: 300},
      ),
    );
    await tester.pumpAndSettle();

    final after = orderGroups(await repo.loadAllGroups(), const []);
    expect(after.first.summary.id, last.id);

    // Home lists it first.
    final homeCards = find.descendant(
      of: find.byKey(const Key('home-groups')),
      matching: find.byType(Text),
    );
    expect(tester.widget<Text>(homeCards.first).data, last.name);
  });

  testWidgets('swipe right pins a group to the top of Home and Groups', (
    tester,
  ) async {
    final repo = await start(tester);
    final groups = orderGroups(await repo.loadAllGroups(), const []);
    final target = groups[2].summary;

    await tester.tap(find.text('Groups').last);
    await tester.pumpAndSettle();
    await tester.drag(
      find.byKey(ValueKey('swipe-${target.id}')).last,
      const Offset(300, 0),
    );
    await tester.pumpAndSettle();

    // Still listed (pinning doesn't remove it), now first with a pin.
    expect(find.text(target.name), findsOneWidget);
    expect(find.byKey(const Key('pinned-icon')), findsOneWidget);
    final top = tester.getTopLeft(find.text(target.name)).dy;
    for (final g in groups) {
      if (g.summary.id == target.id) continue;
      final other = find.text(g.summary.name);
      if (other.evaluate().isNotEmpty) {
        expect(tester.getTopLeft(other.first).dy, greaterThan(top));
      }
    }
    expect(await LocalPrefs.pinnedGroups(), [target.id]);

    // Home shows the same order.
    await tester.tap(find.text('Home').last);
    await tester.pumpAndSettle();
    final homeCards = find.descendant(
      of: find.byKey(const Key('home-groups')),
      matching: find.byType(Text),
    );
    expect(tester.widget<Text>(homeCards.first).data, target.name);

    // Swiping right again unpins it.
    await tester.drag(
      find.byKey(ValueKey('home-swipe-${target.id}')).last,
      const Offset(300, 0),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('pinned-icon')), findsNothing);
    expect(await LocalPrefs.pinnedGroups(), isEmpty);
  });

  testWidgets('hold and drag a group to the top pins it there', (tester) async {
    final repo = await start(tester);
    await tester.tap(find.text('Groups').last);
    await tester.pumpAndSettle();
    final groups = orderGroups(await repo.loadAllGroups(), const []);
    final first = groups[0].summary;
    final second = groups[1].summary;

    final from = tester.getCenter(find.text(second.name));
    final to = tester.getTopLeft(find.text(first.name));
    final gesture = await tester.startGesture(from);
    await tester.pump(const Duration(seconds: 1)); // Hold.
    // Move in small steps, as a finger would.
    for (var y = from.dy; y > to.dy - 40; y -= 20) {
      await gesture.moveTo(Offset(from.dx, y));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await tester.pump(const Duration(milliseconds: 300));
    await gesture.up();
    await tester.pumpAndSettle();

    expect(await LocalPrefs.pinnedGroups(), [second.id]);
    expect(
      tester.getTopLeft(find.text(second.name)).dy,
      lessThan(tester.getTopLeft(find.text(first.name)).dy),
    );
  });

  testWidgets('a group that gets settled comes up just under the pinned one', (
    tester,
  ) async {
    final repo = await start(tester);
    final groups = orderGroups(await repo.loadAllGroups(), const []);
    final pinned = groups.first.summary;
    await repo.setPinned(pinned.id, true);

    // The lowest group where I owe or am owed something.
    final owing = groups.lastWhere(
      (g) => g.summary.id != pinned.id && g.summary.myBalances.isNotEmpty,
    );
    final me = owing.me!.id;
    final mine = owing.summary.myBalances.first;
    final other = owing.members.firstWhere(
      (m) => !m.isMe && (owing.balances[mine.currency]?[m.id] ?? 0) != 0,
    );
    await repo.recordPayment(
      groupId: owing.summary.id,
      fromMemberId: mine.isNegative ? me : other.id,
      toMemberId: mine.isNegative ? other.id : me,
      amount: mine.abs(),
    );
    await tester.pumpAndSettle();

    final after = orderGroups(
      await repo.loadAllGroups(),
      repo.loadedPinnedGroups!,
    );
    expect(after[0].summary.id, pinned.id);
    expect(after[1].summary.id, owing.summary.id);
  });

  testWidgets('"Swipe right to pin" shows until a group is first pinned', (
    tester,
  ) async {
    final repo = await start(tester);
    expect((await repo.loadAllGroups()).length, greaterThanOrEqualTo(3));
    final hint = find.byKey(const Key('pin-hint'));

    // Home and Groups each show it once.
    expect(hint, findsOneWidget);
    expect(find.text('Swipe right to pin this group'), findsOneWidget);
    await tester.tap(find.text('Groups').last);
    await tester.pumpAndSettle();
    expect(hint, findsOneWidget);

    // Pin, then unpin: the tip stays gone, also after a restart.
    final id = orderGroups(
      await repo.loadAllGroups(),
      const [],
    ).first.summary.id;
    await repo.setPinned(id, true);
    await tester.pumpAndSettle();
    expect(hint, findsNothing);
    await repo.setPinned(id, false);
    await tester.pumpAndSettle();
    expect(hint, findsNothing);
    expect(await LocalPrefs.pinUsed(), isTrue);
  });

  testWidgets('pin tip needs 3 or more groups and goes on an unsettled one', (
    tester,
  ) async {
    final repo = await start(tester);
    final groups = orderGroups(await repo.loadAllGroups(), const []);
    final settled = groups.where((g) => g.isSettled).toList();
    final open = groups.firstWhere((g) => !g.isSettled);
    expect(settled, isNotEmpty);

    expect(pinHintGroup(groups, count: 2, due: true), isNull);
    expect(pinHintGroup(groups, count: 3, due: false), isNull);
    expect(
      pinHintGroup([...settled, ...groups], count: 3, due: true),
      open.summary.id,
    );
    expect(
      pinHintGroup(settled, count: 3, due: true),
      settled.first.summary.id,
    );
  });
}
