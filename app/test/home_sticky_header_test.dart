import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'free_features_test.dart' show start;

/// Home keeps the logo, squareUp365 name and bell pinned at the top while the
/// page scrolls underneath.
void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('home header stays put when the page scrolls', (tester) async {
    await start(tester);

    final header = find.byKey(const Key('home-sticky-header'));
    expect(header, findsOneWidget);
    expect(
      find.descendant(
        of: header,
        matching: find.byKey(const Key('notification-bell')),
      ),
      findsOneWidget,
    );
    final before = tester.getRect(header);

    final list = find
        .byWidgetPredicate(
          (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
        )
        .first;
    final groups = find.text('Your Groups');
    final groupsTop = tester.getRect(groups).top;
    await tester.drag(list, const Offset(0, -150));
    await tester.pumpAndSettle();

    // The page moved, the header didn't.
    expect(tester.getRect(groups).top, lessThan(groupsTop));
    expect(tester.getRect(header), before);
    expect(header.hitTestable(), findsOneWidget);
  });
}
