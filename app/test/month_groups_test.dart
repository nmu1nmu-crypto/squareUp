import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:squared/src/widgets/common.dart';

import 'free_features_test.dart' show start;

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('month labels are mmm-yy', () {
    expect(monthLabel(DateTime(2026, 11, 3)), 'Nov-26');
    expect(monthLabel(DateTime(2030, 1, 31)), 'Jan-30');
  });

  testWidgets('older activity folds into collapsed months', (tester) async {
    await start(tester);
    await tester.tap(find.text('Activity').last);
    await tester.pumpAndSettle();

    // Recent rows show; "Party food" (80 days ago) hides in its month.
    expect(find.text('Party food'), findsNothing);
    final month = find.byKey(
      Key(
        'month-${monthLabel(DateTime.now().subtract(const Duration(days: 80)))}',
      ),
    );
    await tester.scrollUntilVisible(month, 300);
    await tester.ensureVisible(month);
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: month, matching: find.byIcon(Icons.add_rounded)),
      findsOneWidget,
    );

    await tester.tap(month);
    await tester.pumpAndSettle();
    expect(find.text('Party food'), findsOneWidget);
    expect(
      find.descendant(of: month, matching: find.byIcon(Icons.remove_rounded)),
      findsOneWidget,
    );

    await tester.tap(month);
    await tester.pumpAndSettle();
    expect(find.text('Party food'), findsNothing);
  });

  testWidgets('settled groups say to swipe left to archive', (tester) async {
    await start(tester);
    await tester.tap(find.text('Groups').last);
    await tester.pumpAndSettle();
    final hint = find.byKey(const Key('archive-hint'));
    await tester.scrollUntilVisible(hint, 200);
    expect(hint, findsOneWidget);
    expect(
      find.ancestor(
        of: find.text('Christmas Party'),
        matching: find.ancestor(of: hint, matching: find.byType(Card)),
      ),
      findsWidgets,
    );
    expect(find.text('Swipe left to archive this group'), findsOneWidget);
  });
}
