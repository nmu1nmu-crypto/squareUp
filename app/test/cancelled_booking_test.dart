import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'free_features_test.dart' show start;

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('a booking cancelled by email shows as "Cancelled booking"', (
    tester,
  ) async {
    final repo = await start(tester);
    final greece = await repo.loadGroup('g-greece');
    final dinner = greece.expenses.firstWhere(
      (e) => e.description == 'Taverna dinner',
    );
    // What import_booking_email does with a cancellation email.
    await repo.deleteExpense('g-greece', dinner.id, note: 'Booking cancelled');
    await tester.pumpAndSettle();

    await tester.tap(find.text('Activity').last);
    await tester.pumpAndSettle();
    final row = find.byKey(const Key('deleted-Taverna dinner'));
    expect(row, findsOneWidget);
    expect(
      find.descendant(of: row, matching: find.text('Cancelled booking')),
      findsOneWidget,
    );
    // An ordinary delete still says Deleted.
    expect(
      find.descendant(
        of: find.byKey(const Key('deleted-Beach umbrellas')),
        matching: find.text('Deleted'),
      ),
      findsOneWidget,
    );
  });
}
