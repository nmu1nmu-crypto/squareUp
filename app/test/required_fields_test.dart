import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:squared/src/theme.dart';

import 'free_features_test.dart' show start;

/// Required fields show a red outline until something is typed in them.
void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Color? outline(WidgetTester tester, String key) {
    final field = tester.widget<TextField>(find.byKey(Key(key)));
    final border = field.decoration?.enabledBorder;
    return border is OutlineInputBorder ? border.borderSide.color : null;
  }

  testWidgets('Add Expense: description is red until filled in', (
    tester,
  ) async {
    await start(tester);
    await tester.tap(find.byKey(const Key('nav-add')));
    await tester.pumpAndSettle();

    final red = requiredColor(tester.element(find.byKey(const Key('amount'))));
    expect(outline(tester, 'description'), red);

    await tester.enterText(find.byKey(const Key('description')), 'Taxi');
    await tester.pumpAndSettle();
    expect(outline(tester, 'description'), isNot(red));
  });
}
