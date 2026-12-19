import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'free_features_test.dart' show start;

/// Tapping Home in the tab bar always lands on the top of the Home page.
void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  double offset(WidgetTester tester) {
    final list = tester.widget<CustomScrollView>(
      find.byKey(const Key('home-list')),
    );
    return list.controller!.offset;
  }

  testWidgets('tapping Home while on Home scrolls back up', (tester) async {
    await start(tester);
    await tester.drag(
      find.byKey(const Key('home-list')),
      const Offset(0, -150),
    );
    await tester.pumpAndSettle();
    expect(offset(tester), greaterThan(0));

    await tester.tap(find.text('Home'));
    await tester.pumpAndSettle();
    expect(offset(tester), 0);
  });

  testWidgets('coming back to Home from another tab starts at the top', (
    tester,
  ) async {
    await start(tester);
    await tester.drag(
      find.byKey(const Key('home-list')),
      const Offset(0, -150),
    );
    await tester.pumpAndSettle();
    expect(offset(tester), greaterThan(0));

    await tester.tap(find.text('Activity').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Home'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('home-list')), findsOneWidget);
    expect(offset(tester), 0);
  });
}
