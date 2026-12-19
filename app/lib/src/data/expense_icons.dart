import 'package:material_ui/material_ui.dart';

import 'models.dart';

/// A category and a more specific icon guessed from an expense description,
/// e.g. "Padel court booking" → Sport with a racket icon.
class ExpenseGuess {
  const ExpenseGuess(this.categoryId, this.icon);
  final String categoryId;
  final IconData icon;
}

class _Rule {
  const _Rule(this.categoryId, this.icon, this.keywords);
  final String categoryId;
  final IconData icon;

  /// Lower-case words or phrases. Matched as whole words; a trailing "s"
  /// or "es" on the text is also accepted ("drinks" matches "drink").
  final List<String> keywords;
}

// When several rules match, the keyword that appears first in the text wins
// ("Drinks after padel" is a drink), and at the same spot the longer phrase
// wins ("uber eats" over "uber").
const _rules = <_Rule>[
  // ---------------------------------------------------------------- sport
  _Rule('padel', Icons.sports_tennis_rounded, ['padel']),
  _Rule('sport', Icons.sports_tennis_rounded, [
    'tennis',
    'squash',
    'badminton',
    'pickleball',
    'court',
    'racket',
    'racquet',
  ]),
  _Rule('sport', Icons.sports_golf_rounded, [
    'golf',
    'tee time',
    'driving range',
    'green fee',
    'footgolf',
  ]),
  _Rule('sport', Icons.sports_soccer_rounded, [
    'football',
    'soccer',
    '5 a side',
    'five a side',
    '5-a-side',
    'pitch',
  ]),
  _Rule('sport', Icons.sports_basketball_rounded, ['basketball', 'netball']),
  _Rule('sport', Icons.sports_cricket_rounded, ['cricket']),
  _Rule('sport', Icons.sports_rugby_rounded, ['rugby']),
  _Rule('sport', Icons.pool_rounded, ['swim', 'swimming', 'pool', 'lido']),
  _Rule('sport', Icons.downhill_skiing_rounded, [
    'ski',
    'skiing',
    'lift pass',
    'snowboard',
    'ski hire',
  ]),
  _Rule('sport', Icons.fitness_center_rounded, [
    'gym',
    'fitness',
    'crossfit',
    'personal trainer',
    'boxing',
    'climbing',
    'bouldering',
  ]),
  _Rule('sport', Icons.self_improvement_rounded, ['yoga', 'pilates']),
  _Rule('sport', Icons.directions_bike_rounded, ['cycling', 'spin class']),
  _Rule('sport', Icons.directions_run_rounded, [
    'parkrun',
    'marathon',
    'race entry',
    'half marathon',
  ]),
  _Rule('sport', Icons.sports_rounded, ['sport', 'match', 'game ticket']),

  // ---------------------------------------------------------------- food
  _Rule('food', Icons.local_cafe_rounded, [
    'coffee',
    'cafe',
    'café',
    'latte',
    'cappuccino',
    'starbucks',
    'costa',
    'pret',
    'tea',
  ]),
  _Rule('food', Icons.local_pizza_rounded, ['pizza', 'pizzeria']),
  _Rule('food', Icons.icecream_rounded, ['ice cream', 'gelato']),
  _Rule('food', Icons.free_breakfast_rounded, ['breakfast', 'brunch']),
  _Rule('food', Icons.lunch_dining_rounded, [
    'burger',
    'mcdonalds',
    "mcdonald's",
    'kfc',
    'nandos',
    "nando's",
    'chippy',
    'fish and chips',
  ]),
  _Rule('food', Icons.delivery_dining_rounded, [
    'takeaway',
    'take away',
    'deliveroo',
    'uber eats',
    'just eat',
    'doordash',
  ]),
  _Rule('food', Icons.sports_bar_rounded, ['beer', 'pint', 'pub', 'brewery']),
  _Rule('food', Icons.wine_bar_rounded, ['wine', 'prosecco', 'champagne']),
  _Rule('food', Icons.local_bar_rounded, [
    'drink',
    'bar',
    'cocktail',
    'bottomless',
  ]),
  _Rule('food', Icons.restaurant_rounded, [
    'dinner',
    'lunch',
    'restaurant',
    'meal',
    'food',
    'curry',
    'sushi',
    'tapas',
    'steak',
    'bbq',
    'barbecue',
    'eat',
    'eating out',
  ]),
  _Rule('food', Icons.cake_rounded, ['cake', 'bakery', 'dessert']),

  // ------------------------------------------------------------ groceries
  _Rule('groceries', Icons.shopping_cart_rounded, [
    'grocery',
    'groceries',
    'supermarket',
    'tesco',
    'sainsbury',
    'asda',
    'aldi',
    'lidl',
    'waitrose',
    'morrisons',
    'co-op',
    'co op',
    'm&s food',
    'ocado',
    'costco',
    'food shop',
    'big shop',
    'whole foods',
  ]),

  // ------------------------------------------------------------ transport
  _Rule('transport', Icons.local_gas_station_rounded, [
    'petrol',
    'fuel',
    'diesel',
    'gas station',
  ]),
  _Rule('transport', Icons.ev_station_rounded, ['ev charging', 'charging']),
  _Rule('transport', Icons.local_parking_rounded, ['parking', 'car park']),
  _Rule('transport', Icons.car_rental_rounded, [
    'car hire',
    'car rental',
    'rental car',
    'hire car',
  ]),
  _Rule('transport', Icons.train_rounded, [
    'train',
    'rail',
    'railcard',
    'trainline',
    'eurostar',
  ]),
  _Rule('transport', Icons.subway_rounded, [
    'tube',
    'underground',
    'metro',
    'tfl',
    'oyster',
    'subway',
  ]),
  _Rule('transport', Icons.directions_bus_rounded, ['bus', 'coach', 'tram']),
  _Rule('transport', Icons.directions_boat_rounded, ['ferry', 'boat']),
  _Rule('transport', Icons.local_taxi_rounded, [
    'taxi',
    'uber',
    'cab',
    'lyft',
    'bolt ride',
    'freenow',
  ]),
  _Rule('transport', Icons.toll_rounded, ['toll', 'congestion charge', 'ulez']),
  _Rule('transport', Icons.directions_car_rounded, ['car', 'mot', 'car wash']),

  // --------------------------------------------------------------- travel
  _Rule('travel', Icons.flight_rounded, [
    'flight',
    'plane',
    'airline',
    'easyjet',
    'ryanair',
    'jet2',
    'wizz air',
    'british airways',
    'airport',
    'holiday',
  ]),
  _Rule('travel', Icons.luggage_rounded, ['luggage', 'baggage', 'suitcase']),
  _Rule('travel', Icons.map_rounded, ['tour', 'excursion', 'day trip']),

  // -------------------------------------------------------- accommodation
  _Rule('accommodation', Icons.cottage_rounded, [
    'airbnb',
    'villa',
    'cottage',
    'cabin',
    'chalet',
    'lodge',
  ]),
  _Rule('accommodation', Icons.hotel_rounded, [
    'hotel',
    'hostel',
    'motel',
    'b&b',
    'accommodation',
    'booking.com',
  ]),
  _Rule('accommodation', Icons.cabin_rounded, ['camping', 'campsite', 'tent']),

  // -------------------------------------------------------- entertainment
  _Rule('entertainment', Icons.movie_rounded, [
    'cinema',
    'movie',
    'film',
    'odeon',
    'vue',
    'imax',
  ]),
  _Rule('entertainment', Icons.music_note_rounded, [
    'concert',
    'gig',
    'festival',
    'karaoke',
  ]),
  _Rule('entertainment', Icons.theater_comedy_rounded, [
    'theatre',
    'theater',
    'musical',
    'comedy',
    'show',
  ]),
  _Rule('entertainment', Icons.museum_rounded, [
    'museum',
    'gallery',
    'exhibition',
  ]),
  _Rule('entertainment', Icons.nightlife_rounded, ['club', 'nightclub']),
  _Rule('entertainment', Icons.sports_esports_rounded, [
    'bowling',
    'arcade',
    'escape room',
    'mini golf',
    'crazy golf',
    'game',
  ]),
  _Rule('entertainment', Icons.subscriptions_rounded, [
    'netflix',
    'spotify',
    'disney+',
    'prime video',
    'subscription',
  ]),
  _Rule('entertainment', Icons.attractions_rounded, [
    'theme park',
    'zoo',
    'aquarium',
    'park tickets',
  ]),
  _Rule('entertainment', Icons.local_activity_rounded, ['ticket']),

  // ------------------------------------------------------------ utilities
  _Rule('utilities', Icons.bolt_rounded, [
    'electric',
    'electricity',
    'energy',
    'gas bill',
    'gas and electric',
    'octopus',
  ]),
  _Rule('utilities', Icons.local_fire_department_rounded, ['gas', 'heating']),
  _Rule('utilities', Icons.water_drop_rounded, ['water', 'water bill']),
  _Rule('utilities', Icons.wifi_rounded, [
    'internet',
    'wifi',
    'wi-fi',
    'broadband',
    'virgin media',
    'bt',
  ]),
  _Rule('utilities', Icons.phone_iphone_rounded, [
    'phone',
    'mobile',
    'phone bill',
    'sim',
  ]),
  _Rule('utilities', Icons.tv_rounded, ['tv licence', 'tv license', 'sky tv']),
  _Rule('utilities', Icons.account_balance_rounded, ['council tax']),
  _Rule('utilities', Icons.lightbulb_rounded, ['bill', 'bills', 'utilities']),

  // ----------------------------------------------------------------- rent
  _Rule('rent', Icons.home_rounded, ['rent', 'mortgage', 'landlord']),

  // ------------------------------------------------------------- shopping
  _Rule('shopping', Icons.checkroom_rounded, [
    'clothes',
    'clothing',
    'shoes',
    'zara',
    'primark',
    'h&m',
    'uniqlo',
  ]),
  _Rule('shopping', Icons.chair_rounded, ['ikea', 'furniture', 'sofa']),
  _Rule('shopping', Icons.devices_rounded, [
    'apple',
    'laptop',
    'electronics',
    'currys',
  ]),
  _Rule('shopping', Icons.shopping_bag_rounded, [
    'amazon',
    'shopping',
    'argos',
    'ebay',
    'boots',
  ]),

  // ----------------------------------------------------------------- gifts
  _Rule('gifts', Icons.local_florist_rounded, ['flowers', 'bouquet']),
  _Rule('gifts', Icons.cake_rounded, ['birthday']),
  _Rule('gifts', Icons.card_giftcard_rounded, [
    'gift',
    'present',
    'wedding',
    'leaving do',
    'secret santa',
    'christmas',
  ]),

  // --------------------------------------------------------------- general
  _Rule('general', Icons.cleaning_services_rounded, ['cleaner', 'cleaning']),
  _Rule('general', Icons.local_laundry_service_rounded, ['laundry']),
  _Rule('general', Icons.pets_rounded, ['vet', 'dog', 'cat', 'pet']),
  _Rule('general', Icons.medical_services_rounded, [
    'pharmacy',
    'doctor',
    'dentist',
    'medicine',
    'prescription',
  ]),
  _Rule('general', Icons.content_cut_rounded, ['haircut', 'barber']),
];

final _nonWord = RegExp(r"[^a-z0-9&+.'\-é]+");

/// Lower-cased words separated by single spaces, padded with a space each
/// side so " kw " finds whole words.
String _normalise(String text) =>
    ' ${text.toLowerCase().replaceAll('’', "'").split(_nonWord).where((w) => w.isNotEmpty).join(' ')} ';

/// Where [keyword] first appears in [text] as whole words (allowing a plural
/// "s"/"es"), or -1.
int _find(String text, String keyword) {
  var best = -1;
  for (final suffix in const ['', 's', 'es']) {
    final at = text.indexOf(' $keyword$suffix ');
    if (at >= 0 && (best < 0 || at < best)) best = at;
  }
  return best;
}

/// Best category and icon for [description], or null if nothing fits.
ExpenseGuess? guessExpense(String description) {
  final text = _normalise(description);
  if (text.trim().isEmpty) return null;
  _Rule? best;
  var bestAt = -1;
  var bestLen = 0;
  for (final rule in _rules) {
    for (final kw in rule.keywords) {
      final at = _find(text, kw);
      if (at < 0) continue;
      if (best == null ||
          at < bestAt ||
          (at == bestAt && kw.length > bestLen)) {
        best = rule;
        bestAt = at;
        bestLen = kw.length;
      }
    }
  }
  return best == null ? null : ExpenseGuess(best.categoryId, best.icon);
}

/// Icon to show for a saved expense: the specific one its description
/// suggests when that agrees with its category, else the category's own.
///
/// A Sport expense with nothing more specific in its description shows the
/// group's [sport] ("Court fee" in a football group gets a football).
IconData expenseIcon(String categoryId, String description, {Sport? sport}) {
  final guess = guessExpense(description);
  if (guess != null && guess.categoryId == categoryId) return guess.icon;
  if (sport != null && categoryId == 'sport') return sport.icon;
  return categoryById(categoryId).icon;
}
