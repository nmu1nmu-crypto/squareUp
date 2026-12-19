import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'free_features_test.dart' show reveal, start;

/// A picker opened while typing must put the keyboard away, or the keyboard
/// covers the picker (seen with Category after typing the amount).
void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('Category picker closes the keyboard and keeps it closed', (
    tester,
  ) async {
    await start(tester);
    await tester.tap(find.byKey(const Key('nav-add')));
    await tester.pumpAndSettle();

    await tester.enterText(find.byKey(const Key('amount')), '158');
    await tester.pumpAndSettle();
    expect(tester.testTextInput.isVisible, isTrue);

    await reveal(tester, find.byKey(const Key('category')));
    await tester.tap(find.byKey(const Key('category')));
    await tester.pumpAndSettle();
    expect(find.text('Category'), findsWidgets);
    expect(tester.testTextInput.isVisible, isFalse);

    // Picking one does not bring the keyboard back.
    await tester.tap(find.text('Transport').last);
    await tester.pumpAndSettle();
    expect(tester.testTextInput.isVisible, isFalse);
  });
}
