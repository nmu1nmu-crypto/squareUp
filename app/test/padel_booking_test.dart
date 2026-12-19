import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:squared/src/data/booking.dart';
import 'package:squared/src/data/models.dart';

import 'free_features_test.dart' show start;

class _FakeSearch implements VenueSearch {
  final queries = <String>[];
  @override
  Future<List<Venue>> search(String query) async {
    queries.add(query);
    return const [
      Venue(
        name: 'Rocket Padel Battersea',
        address: 'Battersea, London, United Kingdom',
        lat: 51.4769,
        lng: -0.1488,
      ),
    ];
  }
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('booking text', () {
    test('only the word booking turns the fields on', () {
      expect(mentionsBooking('Booking'), isTrue);
      expect(mentionsBooking('Court booking Sunday'), isTrue);
      expect(mentionsBooking('2 bookings'), isTrue);
      expect(mentionsBooking('Balls'), isFalse);
      expect(mentionsBooking('Bookingham'), isFalse);
    });

    test('slot reads like "booked 20/12/2027 10:30 - 12:30"', () {
      final slot = BookingSlot(
        date: DateTime(2027, 12, 20),
        start: const TimeOfDay(hour: 10, minute: 30),
        end: const TimeOfDay(hour: 12, minute: 30),
      );
      expect(slot.label, 'booked 20/12/2027 10:30 - 12:30');
      expect(slot.isoDate, '2027-12-20');
      expect(slot.isValid, isTrue);
      expect(
        BookingSlot.fromColumns('2027-12-20', '10:30:00', '12:30:00')!.label,
        slot.label,
      );
      expect(BookingSlot.fromColumns(null, '10:30', '12:30'), isNull);
    });

    test('Photon results become venues with a pin and short address', () {
      final venues = PhotonVenueSearch.parse({
        'features': [
          {
            'geometry': {
              'coordinates': [-0.1488, 51.4769],
            },
            'properties': {
              'name': 'Rocket Padel Battersea',
              'street': 'Prince of Wales Drive',
              'housenumber': '1',
              'city': 'London',
              'country': 'United Kingdom',
            },
          },
          {
            'properties': {'street': 'No name road'},
          },
        ],
      });
      expect(venues, hasLength(1));
      expect(
        venues.single.address,
        '1 Prince of Wales Drive, London, United Kingdom',
      );
      expect(venues.single.lat, 51.4769);
      expect(venues.single.lng, -0.1488);
    });
  });

  testWidgets('padel booking: venue search, time slot, remembered venue', (
    tester,
  ) async {
    final fake = _FakeSearch();
    venueSearch = fake;
    final repo = await start(tester);
    final padel = await repo.createGroup(
      name: 'Sunday Padel',
      kind: GroupKind.padel,
      currency: 'GBP',
    );
    final router = GoRouter.of(tester.element(find.byType(Scaffold).first));

    router.push('/add?group=$padel');
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('amount')), '30');
    await tester.enterText(find.byKey(const Key('description')), 'Balls');
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('venue')), findsNothing);

    await tester.enterText(
      find.byKey(const Key('description')),
      'Court booking',
    );
    await tester.pumpAndSettle();
    expect(find.text('Search for the club'), findsOneWidget);

    // Search the map and pick the club.
    await tester.tap(find.byKey(const Key('venue')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('venue-query')), 'rocket');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(fake.queries, ['rocket']);
    await tester.tap(find.text('Rocket Padel Battersea'));
    await tester.pumpAndSettle();
    expect(find.text('Rocket Padel Battersea'), findsOneWidget);

    // Date, then start and end time (90 minutes later by default).
    await tester.ensureVisible(find.byKey(const Key('booking-date')));
    await tester.tap(find.byKey(const Key('booking-date')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    final summary = tester
        .widget<Text>(find.byKey(const Key('booking-summary')))
        .data!;
    // Late in the evening the end time stops at 23:59 on the same day.
    expect(
      summary,
      matches(RegExp(r'^booked \d\d/\d\d/\d{4} \d\d:00 - (\d\d:30|23:59)$')),
    );

    await tester.tap(find.byKey(const Key('save')));
    await tester.pumpAndSettle();

    final saved = (await repo.loadGroup(padel)).expenses.single;
    expect(saved.venue?.name, 'Rocket Padel Battersea');
    expect(saved.venue?.lat, 51.4769);
    expect(saved.booking?.label, summary);

    // Next booking starts with the same club.
    router.push('/add?group=$padel');
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('description')), 'Booking');
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byKey(const Key('venue')),
        matching: find.text('Rocket Padel Battersea'),
      ),
      findsOneWidget,
    );
    // Picking a date reuses last time's slot without asking again.
    await tester.ensureVisible(find.byKey(const Key('booking-date')));
    await tester.tap(find.byKey(const Key('booking-date')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('booking-summary')), findsOneWidget);
    expect(
      tester.widget<Text>(find.byKey(const Key('booking-summary'))).data,
      summary,
    );
  });

  testWidgets('other group types never show the booking fields', (
    tester,
  ) async {
    venueSearch = _FakeSearch();
    final repo = await start(tester);
    final trip = await repo.createGroup(
      name: 'Hotel trip',
      kind: GroupKind.trip,
      currency: 'GBP',
    );
    GoRouter.of(tester.element(find.byType(Scaffold).first))
        .push('/add?group=$trip');
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('description')),
      'Hotel booking',
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('venue')), findsNothing);
    expect(find.byKey(const Key('booking-date')), findsNothing);
  });
}
