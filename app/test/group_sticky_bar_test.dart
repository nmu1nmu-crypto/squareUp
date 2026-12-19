import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'free_features_test.dart' show start;

/// The group page keeps the group's name pinned at the top once the cover
/// scrolls away. Uses Greece Trip: House Bills' page is now too short to
/// scroll past the cover on this screen size.
void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('scrolling a group shows the sticky bar with its name', (
    tester,
  ) async {
    await start(tester);
    await tester.tap(find.text('Groups').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Greece Trip'));
    await tester.pumpAndSettle();

    final bar = find.byKey(const Key('group-sticky-bar'));
    expect(bar, findsNothing);

    final list = find
        .byWidgetPredicate(
          (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
        )
        .first;
    await tester.drag(list, const Offset(0, -400));
    await tester.pumpAndSettle();

    expect(bar, findsOneWidget);
    expect(
      find.descendant(of: bar, matching: find.text('Greece Trip')),
      findsOneWidget,
    );
    expect(tester.getRect(bar).top, 0);

    // Back on the bar still works.
    await tester.tap(
      find.descendant(of: bar, matching: find.byTooltip('Back')),
    );
    await tester.pumpAndSettle();
    expect(bar, findsNothing);
    expect(find.text('Golf Weekend'), findsOneWidget);

    // Scrolling back to the top hides it again.
    await tester.tap(find.text('Greece Trip'));
    await tester.pumpAndSettle();
    await tester.drag(list, const Offset(0, -400));
    await tester.pumpAndSettle();
    await tester.drag(list, const Offset(0, 600));
    await tester.pumpAndSettle();
    expect(bar, findsNothing);
  });
}
