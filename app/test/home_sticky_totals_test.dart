import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:squared/src/data/models.dart';

import 'free_features_test.dart' show start;

/// Home: the greeting scrolls away, then the two totals stick under the logo
/// while the groups scroll beneath. Settle up is a footer above the menu.
void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('totals stick under the logo, settle up stays at the bottom', (
    tester,
  ) async {
    final repo = await start(tester);
    // Plenty of groups so the page has to scroll.
    for (final name in ['Ski', 'Flat', 'Lunch club']) {
      await repo.createGroup(
        name: name,
        kind: GroupKind.other,
        currency: 'GBP',
      );
    }
    await tester.pumpAndSettle();

    final header = find.byKey(const Key('home-sticky-header'));
    final totals = find.byKey(const Key('home-sticky-totals'));
    final footer = find.byKey(const Key('home-settle-footer'));
    expect(find.text('Settle with Friends'), findsOneWidget);
    expect(
      find.descendant(of: footer, matching: find.text('Settle with Friends')),
      findsOneWidget,
    );
    final footerBefore = tester.getRect(footer);
    final headerBottom = tester.getRect(header).bottom;

    await tester.drag(
      find.byKey(const Key('home-list')),
      const Offset(0, -600),
    );
    await tester.pumpAndSettle();

    // The greeting has gone, the totals sit right under the logo bar.
    expect(
      find.text("Here's your balance overview").hitTestable(),
      findsNothing,
    );
    expect(tester.getRect(totals).top, closeTo(headerBottom, 1));
    expect(
      find.descendant(of: totals, matching: find.text('You are owed')),
      findsOneWidget,
    );
    // Settle up didn't move.
    expect(tester.getRect(footer), footerBefore);
    expect(footer.hitTestable(), findsOneWidget);
  });

  testWidgets('total cards are 15% shorter', (tester) async {
    await start(tester);
    // The largest iPhone; smaller phones tighten the cards further.
    tester.view.physicalSize = const Size(440, 956) * 3;
    await tester.pumpAndSettle();
    final h = tester.getSize(find.byKey(const Key('total-card')).first).height;
    // Was 108.7 at this size.
    expect(h, closeTo(108.66 * 0.85, 1.5));
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));
}
