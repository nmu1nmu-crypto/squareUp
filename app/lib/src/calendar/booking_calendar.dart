import 'package:add_2_calendar/add_2_calendar.dart';
import 'package:material_ui/material_ui.dart';

import '../data/models.dart';

/// Opens the phone's own "New Event" sheet. Tests swap it for a fake.
/// Resolves true when the person saved the event.
Future<bool> Function(Event event) calendarAdd = Add2Calendar.addEvent2Cal;

/// The calendar event for a booked slot (a padel court), or null when the
/// expense has no booked date and time.
Event? bookingEvent(ExpenseItem e, {String? groupName}) {
  final b = e.booking;
  if (b == null) return null;
  final day = b.date;
  final start = DateTime(
    day.year,
    day.month,
    day.day,
    b.start.hour,
    b.start.minute,
  );
  final end = DateTime(day.year, day.month, day.day, b.end.hour, b.end.minute);
  final venue = e.venue;
  return Event(
    title: e.description,
    location: venue == null ? null : [venue.name, ?venue.address].join(', '),
    description: [
      if (groupName != null) '$groupName · ${e.amount.format()}',
      if (e.notes?.trim() case final n? when n.isNotEmpty) n,
    ].join('\n'),
    startDate: start,
    endDate: end,
    iosParams: const IOSParams(reminder: Duration(hours: 1)),
  );
}

/// Adds the booking to the phone's calendar, through the phone's own
/// "New Event" sheet so the person can check it and pick a calendar.
Future<void> addBookingToCalendar(
  BuildContext context,
  ExpenseItem e, {
  String? groupName,
}) async {
  final event = bookingEvent(e, groupName: groupName);
  if (event == null) return;
  final messenger = ScaffoldMessenger.maybeOf(context);
  try {
    final saved = await calendarAdd(event);
    if (saved) {
      messenger?.showSnackBar(
        SnackBar(content: Text('Added "${e.description}" to your calendar')),
      );
    }
  } catch (_) {
    messenger?.showSnackBar(
      const SnackBar(content: Text("Couldn't open your calendar")),
    );
  }
}
