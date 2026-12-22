import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';

/// Where a padel court booking is: the club's exact name from a map search,
/// or whatever the person typed if the map doesn't know it.
class Venue {
  const Venue({required this.name, this.address, this.lat, this.lng});

  final String name;

  /// One line, e.g. "Battersea, London". Null when typed by hand.
  final String? address;
  final double? lat;
  final double? lng;

  bool get hasPin => lat != null && lng != null;

  Map<String, dynamic> toJson() => {
    'name': name,
    if (address != null) 'address': address,
    if (hasPin) 'lat': lat,
    if (hasPin) 'lng': lng,
  };

  static Venue? fromJson(Map<String, dynamic>? j) {
    final name = (j?['name'] as String?)?.trim();
    if (name == null || name.isEmpty) return null;
    return Venue(
      name: name,
      address: j!['address'] as String?,
      lat: (j['lat'] as num?)?.toDouble(),
      lng: (j['lng'] as num?)?.toDouble(),
    );
  }

  /// A link that opens the venue in the phone's maps app.
  Uri mapsUri({required bool apple}) {
    final query = [name, ?address].join(', ');
    if (apple) {
      return Uri.https('maps.apple.com', '/', {
        'q': name,
        if (hasPin) 'll': '$lat,$lng' else 'address': query,
      });
    }
    return Uri.https('www.google.com', '/maps/search/', {
      'api': '1',
      'query': hasPin ? '$lat,$lng' : query,
    });
  }

  @override
  bool operator ==(Object other) =>
      other is Venue &&
      other.name == name &&
      other.address == address &&
      other.lat == lat &&
      other.lng == lng;

  @override
  int get hashCode => Object.hash(name, address, lat, lng);
}

/// When the court is booked: a day and a start and end time, as the club
/// wrote them (no time zone).
class BookingSlot {
  const BookingSlot({
    required this.date,
    required this.start,
    required this.end,
  });

  /// Only the year, month and day are used.
  final DateTime date;
  final TimeOfDay start;
  final TimeOfDay end;

  /// The end is after the start on the same day.
  bool get isValid => _minutes(end) > _minutes(start);

  Duration get length => Duration(minutes: _minutes(end) - _minutes(start));

  /// "20/12/2027".
  String get dateText =>
      '${_two(date.day)}/${_two(date.month)}/${date.year.toString().padLeft(4, '0')}';

  /// "10:30 - 12:30".
  String get timeText => '${formatTime(start)} - ${formatTime(end)}';

  /// "booked 20/12/2027 10:30 - 12:30".
  String get label => 'booked $dateText $timeText';

  /// For the database: date "2027-12-20", times "10:30".
  String get isoDate =>
      '${date.year.toString().padLeft(4, '0')}-${_two(date.month)}-${_two(date.day)}';

  static String formatTime(TimeOfDay t) => '${_two(t.hour)}:${_two(t.minute)}';

  /// Reads "10:30" or "10:30:00".
  static TimeOfDay? parseTime(String? s) {
    final m = RegExp(r'^(\d{1,2}):(\d{2})').firstMatch(s ?? '');
    if (m == null) return null;
    return TimeOfDay(hour: int.parse(m[1]!), minute: int.parse(m[2]!));
  }

  /// Rebuilds a slot from database columns. Null unless all three are set.
  static BookingSlot? fromColumns(Object? date, Object? start, Object? end) {
    final d = DateTime.tryParse(date as String? ?? '');
    final s = parseTime(start as String?);
    final e = parseTime(end as String?);
    if (d == null || s == null || e == null) return null;
    return BookingSlot(
      date: DateTime(d.year, d.month, d.day),
      start: s,
      end: e,
    );
  }

  static int _minutes(TimeOfDay t) => t.hour * 60 + t.minute;
  static String _two(int n) => n.toString().padLeft(2, '0');
}

/// True when the description talks about a booking ("Court booking",
/// "Booking - Sunday"), so Add Expense shows the venue and time fields.
bool mentionsBooking(String description) =>
    RegExp(r'\bbookings?\b', caseSensitive: false).hasMatch(description);

/// Looks up places by name. The app uses [PhotonVenueSearch]; tests swap in
/// their own.
abstract class VenueSearch {
  Future<List<Venue>> search(String query);
}

/// Free place search over OpenStreetMap data from Photon (photon.komoot.io).
/// No API key or account; built for search-as-you-type. Results must credit
/// OpenStreetMap, which the venue screen does.
class PhotonVenueSearch implements VenueSearch {
  PhotonVenueSearch({http.Client? client, this.language = 'en'})
    : _client = client ?? http.Client();

  final http.Client _client;
  final String language;

  @override
  Future<List<Venue>> search(String query) async {
    final q = query.trim();
    if (q.length < 3) return const [];
    final res = await _client
        .get(
          Uri.https('photon.komoot.io', '/api/', {
            'q': q,
            'limit': '10',
            'lang': language,
          }),
          headers: const {'User-Agent': 'squareUp365-app'},
        )
        .timeout(const Duration(seconds: 8));
    if (res.statusCode != 200) {
      throw VenueSearchException('Map search is unavailable right now.');
    }
    return parse(jsonDecode(utf8.decode(res.bodyBytes)));
  }

  /// Turns Photon's GeoJSON into venues, best match first, without repeats.
  static List<Venue> parse(Object? json) {
    final features = (json is Map ? json['features'] : null) as List? ?? [];
    final out = <Venue>[];
    for (final f in features.whereType<Map>()) {
      final p = (f['properties'] as Map?) ?? const {};
      final name = (p['name'] as String?)?.trim();
      if (name == null || name.isEmpty) continue;
      final coords = ((f['geometry'] as Map?)?['coordinates'] as List?) ?? [];
      final street = [
        p['housenumber'],
        p['street'],
      ].whereType<String>().join(' ');
      final address =
          [street, p['district'], p['city'] ?? p['county'], p['country']]
              .whereType<String>()
              .where((s) => s.trim().isNotEmpty && s != name)
              .toSet()
              .join(', ');
      final v = Venue(
        name: name,
        address: address.isEmpty ? null : address,
        lng: coords.length == 2 ? (coords[0] as num).toDouble() : null,
        lat: coords.length == 2 ? (coords[1] as num).toDouble() : null,
      );
      if (!out.any((o) => o.name == v.name && o.address == v.address)) {
        out.add(v);
      }
    }
    return out;
  }
}

class VenueSearchException implements Exception {
  VenueSearchException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// The search the venue screen uses. Tests replace it.
VenueSearch venueSearch = PhotonVenueSearch();
