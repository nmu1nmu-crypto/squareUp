import 'package:add_2_calendar/add_2_calendar.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:squared/src/calendar/booking_calendar.dart';
import 'package:squared/src/data/booking.dart';
import 'package:squared/src/data/models.dart';
import 'package:squared_core/squared_core.dart';

import 'free_features_test.dart' show reveal, start;

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('a booked court: calendar icon, swipe left and Add to calendar', (
    tester,
  ) async {
    final added = <Event>[];
    var save = false; // the first time, the person cancels Apple's sheet
    calendarAdd = (event) async {
      added.add(event);
      return save;
    };
    calendarAdded.reset();
    addTearDown(() => calendarAdd = Add2Calendar.addEvent2Cal);
    addTearDown(calendarAdded.reset);

    final repo = await start(tester);
    await repo.addExpense(
      NewExpense(
        groupId: 'g-greece',
        description: 'Padel booking – Court 2',
        currency: 'GBP',
        amountMinor: 9120,
        method: SplitMethod.equal,
        categoryId: 'sport',
        paid: const {'me1': 9120},
        owed: const {'me1': 2280, 'tom1': 2280, 'james1': 2280, 'sarah1': 2280},
        notes: 'Reference: RZoC2K1',
        venue: const Venue(name: 'Padelstars, Chigwell', address: 'IG7 5AB'),
        booking: BookingSlot(
          date: DateTime(2026, 12, 27),
          start: const TimeOfDay(hour: 17, minute: 0),
          end: const TimeOfDay(hour: 19, minute: 0),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Greece Trip'));
    await tester.pumpAndSettle();

    final group = await repo.loadGroup('g-greece');
    final padel = group.expenses.firstWhere(
      (e) => e.description.startsWith('Padel'),
    );
    final dinner = group.expenses.firstWhere(
      (e) => e.description == 'Taverna dinner',
    );
    // Only the booked one gets the icon.
    expect(find.byKey(Key('calendar-icon-${padel.id}')), findsOneWidget);
    expect(find.byKey(Key('calendar-icon-${dinner.id}')), findsNothing);

    // Swipe left: the phone's New Event sheet opens; the row stays.
    final row = find.byKey(Key('calendar-swipe-${padel.id}'));
    await reveal(tester, row);
    await tester.drag(row, const Offset(-500, 0));
    await tester.pumpAndSettle();
    expect(added, hasLength(1));
    final event = added.single;
    expect(event.title, 'Padel booking – Court 2');
    expect(event.startDate, DateTime(2026, 12, 27, 17));
    expect(event.endDate, DateTime(2026, 12, 27, 19));
    expect(event.location, 'Padelstars, Chigwell, IG7 5AB');
    expect(event.description, contains('Greece Trip · £91.20'));
    expect(event.description, contains('RZoC2K1'));
    // Cancelled: nothing changes, it can still be added.
    expect(row, findsOneWidget);
    expect(find.byKey(Key('calendar-icon-${padel.id}')), findsOneWidget);

    // Added from the expense details: the button, the icon and the swipe go.
    save = true;
    await tester.tap(find.text('Padel booking – Court 2'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('add-to-calendar')));
    await tester.pumpAndSettle();
    expect(added, hasLength(2));
    expect(find.byKey(const Key('add-to-calendar')), findsNothing);
    expect(
      find.text('Added "Padel booking – Court 2" to your calendar'),
      findsOneWidget,
    );
    await tester.tapAt(const Offset(200, 100)); // close the sheet
    await tester.pumpAndSettle();
    expect(find.byKey(Key('calendar-icon-${padel.id}')), findsNothing);
    expect(row, findsNothing);
    expect(
      (await SharedPreferences.getInstance()).getStringList(
        'calendar_added_expenses',
      ),
      [padel.id],
    );
  });
}
