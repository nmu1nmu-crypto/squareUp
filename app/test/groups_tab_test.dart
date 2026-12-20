import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show Key, Scrollable;
import 'package:shared_preferences/shared_preferences.dart';

import 'free_features_test.dart' show start;

/// The Groups tab always opens on the list of groups, never on the last
/// group page that was left open there.
void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<void> tapTab(WidgetTester tester, String label) async {
    await tester.tap(find.text(label).last);
    await tester.pumpAndSettle();
  }

  testWidgets('leaving a group page and coming back shows the groups list', (
    tester,
  ) async {
    await start(tester);
    await tapTab(tester, 'Groups');
    await tester.tap(find.text('House Bills'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('chip-settle')), findsOneWidget);

    await tapTab(tester, 'Profile');
    await tapTab(tester, 'Groups');
    expect(find.byKey(const Key('chip-settle')), findsNothing);
    expect(find.text('House Bills'), findsOneWidget);
    expect(find.text('Golf Weekend'), findsOneWidget);
  });

  testWidgets('a group opened from Home also gives way to the list', (
    tester,
  ) async {
    await start(tester);
    await tester.scrollUntilVisible(find.text('House Bills'), 200);
    // Bring it to the middle: at the very bottom edge the floating + button
    // and tab bar can cover it, depending on how much Home shows above.
    await Scrollable.ensureVisible(
      tester.element(find.text('House Bills')),
      alignment: 0.5,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('House Bills'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('chip-settle')), findsOneWidget);

    await tapTab(tester, 'Home');
    await tapTab(tester, 'Groups');
    expect(find.byKey(const Key('chip-settle')), findsNothing);
    expect(find.text('Golf Weekend'), findsOneWidget);
  });
}
