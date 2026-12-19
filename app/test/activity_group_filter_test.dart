import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'free_features_test.dart' show start;

Finder menuItem(String label) =>
    find.widgetWithText(CheckedPopupMenuItem<String>, label);

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('Activity filters to one group and back to all', (tester) async {
    await start(tester);
    await tester.tap(find.text('Activity').last);
    await tester.pumpAndSettle();

    final filter = find.byKey(const Key('activity-group-filter'));
    expect(
      find.descendant(of: filter, matching: find.text('All groups')),
      findsOneWidget,
    );
    expect(find.text('Taverna dinner'), findsOneWidget);
    expect(find.text('Green fees'), findsOneWidget);

    // Pick Golf Weekend: Greece rows go, golf rows stay.
    await tester.tap(filter);
    await tester.pumpAndSettle();
    await tester.tap(menuItem('Golf Weekend'));
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: filter, matching: find.text('Golf Weekend')),
      findsOneWidget,
    );
    expect(find.text('Green fees'), findsOneWidget);
    expect(find.text('Taverna dinner'), findsNothing);

    // Back to all groups.
    await tester.tap(filter);
    await tester.pumpAndSettle();
    await tester.tap(menuItem('All groups'));
    await tester.pumpAndSettle();
    expect(find.text('Taverna dinner'), findsOneWidget);
    expect(find.text('Green fees'), findsOneWidget);
  });
}
