import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:squared/src/data/models.dart';
import 'package:squared/src/screens/group_extras.dart';

import 'free_features_test.dart' show reveal, start;

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('date range labels', () {
    final now = DateTime(2026, 6, 1);
    expect(
      dateRangeLabel(DateTime(2026, 4, 10), DateTime(2026, 4, 13), now: now),
      '10–13 Apr',
    );
    expect(
      dateRangeLabel(DateTime(2026, 3, 28), DateTime(2026, 4, 2), now: now),
      '28 Mar – 2 Apr',
    );
    expect(
      dateRangeLabel(DateTime(2026, 12, 30), DateTime(2027, 1, 2), now: now),
      '30 Dec 2026 – 2 Jan 2027',
    );
    expect(dateRangeLabel(DateTime(2026, 5, 9), null, now: now), '9 May');
    expect(
      dateRangeLabel(DateTime(2025, 4, 10), DateTime(2025, 4, 13), now: now),
      '10–13 Apr 2025',
    );
  });

  testWidgets('group header: chips, invite link, balances, notes', (
    tester,
  ) async {
    final repo = await start(tester);
    await repo.createGroup(
      name: 'Valencia',
      kind: GroupKind.trip,
      currency: 'GBP',
      startDate: DateTime(2026, 4, 10),
      endDate: DateTime(2026, 4, 13),
    );
    final g = (await repo.loadGroups()).firstWhere((g) => g.name == 'Valencia');
    expect(g.startDate, DateTime(2026, 4, 10));

    await tester.tap(find.text('Greece Trip'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('chip-dates')), findsOneWidget);
    expect(find.byKey(const Key('chip-settle')), findsOneWidget);
    expect(find.text('Add notes'), findsOneWidget);

    // Notes (the chip row scrolls sideways on narrow phones).
    await reveal(tester, find.byKey(const Key('chip-notes')));
    await tester.tap(find.byKey(const Key('chip-notes')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('group-notes-field')),
      'Villa code 4821\nFlight BA123',
    );
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.text('Notes'), findsOneWidget);
    expect(find.text('Add notes'), findsNothing);

    // Balances sheet, from the ... menu (no pill row any more).
    expect(find.byKey(const Key('group-balances')), findsNothing);
    await tester.tap(find.byTooltip('More').first);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('menu-settle')), findsOneWidget);
    expect(find.byKey(const Key('menu-spending')), findsOneWidget);
    await tester.tap(find.byKey(const Key('menu-balances')));
    await tester.pumpAndSettle();
    expect(find.text('Balances'), findsWidgets);
    expect(find.byKey(const Key('balance-me1')), findsOneWidget);
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();

    // Invite link: copy and change.
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String;
        }
        return null;
      },
    );
    await tester.tap(find.byTooltip('More').first);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('menu-invite')));
    await tester.pumpAndSettle();
    expect(find.text('Invite link'), findsOneWidget);
    final first = tester
        .widget<SelectableText>(find.byKey(const Key('invite-url')))
        .data!;
    expect(first, startsWith('https://squareup365.com/join/'));
    await tester.tap(find.byKey(const Key('copy-link')));
    await tester.pumpAndSettle();
    expect(find.text('Link copied'), findsOneWidget);
    expect(copied, first);
    await tester.tap(find.byKey(const Key('change-link')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('confirm-change-link')));
    await tester.pumpAndSettle();
    final second = tester
        .widget<SelectableText>(find.byKey(const Key('invite-url')))
        .data!;
    expect(second, isNot(first));
    expect((await repo.inviteLink('g-greece')).toString(), second);
  });

  testWidgets('padel groups have no dates chip; + adds to the open group', (
    tester,
  ) async {
    final repo = await start(tester);
    final padel = await repo.createGroup(
      name: 'Tuesday Padel',
      kind: GroupKind.padel,
      currency: 'GBP',
    );
    // A group with only me hides Settle up.
    await repo.addMember(padel, 'Sam');
    await tester.tap(find.text('Groups').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tuesday Padel'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('chip-settle')), findsOneWidget);
    expect(find.byKey(const Key('chip-dates')), findsNothing);
    expect(find.byKey(const Key('group-add-expense')), findsNothing);

    // The bottom + opens Add Expense on this group, with a group dropdown.
    await tester.tap(find.byKey(const Key('nav-add')));
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byKey(const Key('group-chip')),
        matching: find.text('Tuesday Padel'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(const Key('group-chip')),
        matching: find.byIcon(Icons.keyboard_arrow_down_rounded),
      ),
      findsOneWidget,
    );
  });

  testWidgets('balance pill: owed, owe and all settled stages', (tester) async {
    await start(tester);
    await tester.tap(find.text('Greece Trip'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('balance-badge-owed')), findsOneWidget);
    expect(find.byKey(const Key('balance-badge-owe')), findsNothing);

    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Golf Weekend'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('balance-badge-owe')), findsOneWidget);

    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Christmas Party'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('Christmas Party'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('balance-badge-settled')), findsOneWidget);
    expect(find.text('All settled up'), findsOneWidget);
  });
}
