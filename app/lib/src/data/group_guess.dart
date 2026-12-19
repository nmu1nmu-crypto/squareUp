import 'models.dart';

/// A group type (and sport, for Sport groups) guessed from the name typed on
/// New group, e.g. "Sunday 5-a-side" → Sport, Football.
class GroupGuess {
  const GroupGuess(this.kind, [this.sport]);
  final GroupKind kind;
  final Sport? sport;

  @override
  bool operator ==(Object other) =>
      other is GroupGuess && other.kind == kind && other.sport == sport;

  @override
  int get hashCode => Object.hash(kind, sport);
}

class _Rule {
  const _Rule(this.guess, this.keywords);
  final GroupGuess guess;

  /// Lower-case words or phrases, matched as whole words. A trailing "s" on
  /// the name is also accepted ("bills" matches "bill").
  final List<String> keywords;
}

GroupGuess _sport(Sport s) => GroupGuess(s.kind, s);

final _rules = <_Rule>[
  // ---------------------------------------------------------------- sports
  _Rule(_sport(Sport.padel), ['padel', 'pádel']),
  _Rule(_sport(Sport.football), [
    'football',
    'footy',
    'soccer',
    'futsal',
    '5 a side',
    '5-a-side',
    '5aside',
    'five a side',
    'five-a-side',
    '7 a side',
    '7-a-side',
    '11 a side',
  ]),
  _Rule(_sport(Sport.tennis), ['tennis', 'squash', 'badminton', 'pickleball']),
  _Rule(_sport(Sport.golf), [
    'golf',
    'golfing',
    'tee time',
    'driving range',
    'footgolf',
  ]),
  _Rule(_sport(Sport.running), [
    'running',
    'run club',
    'parkrun',
    'marathon',
    'half marathon',
    '10k',
    '5k',
    'triathlon',
    'jogging',
  ]),
  _Rule(_sport(Sport.gym), [
    'gym',
    'fitness',
    'crossfit',
    'personal trainer',
    'boxing',
    'climbing',
    'bouldering',
    'yoga',
    'pilates',
    'hyrox',
  ]),
  _Rule(_sport(Sport.cycling), [
    'cycling',
    'cycle',
    'bike',
    'biking',
    'sportive',
    'peloton',
    'spin',
    'mtb',
  ]),
  _Rule(_sport(Sport.skiing), [
    'ski',
    'skiing',
    'snowboard',
    'snowboarding',
    'apres',
    'après',
    'chalet',
    'slopes',
  ]),
  _Rule(_sport(Sport.baseball), ['baseball', 'softball', 'rounders']),
  _Rule(_sport(Sport.basketball), ['basketball', 'netball', 'hoops']),
  _Rule(_sport(Sport.swimming), ['swim', 'swimming', 'lido']),
  _Rule(_sport(Sport.cricket), ['cricket', 'nets']),
  _Rule(_sport(Sport.other), [
    'sport',
    'sports',
    'rugby',
    'hockey',
    'volleyball',
    'surf',
    'surfing',
    'league',
  ]),

  // ---------------------------------------------------------------- trip
  const _Rule(GroupGuess(GroupKind.trip), [
    'trip',
    'holiday',
    'hols',
    'vacation',
    'getaway',
    'weekend away',
    'road trip',
    'travel',
    'travels',
    'tour',
    'interrail',
    'backpacking',
    'cruise',
    'festival',
    'retreat',
    'honeymoon',
    // Places people often name trips after.
    'greece', 'spain', 'italy', 'france', 'portugal', 'croatia', 'turkey',
    'cyprus', 'malta', 'morocco', 'egypt', 'dubai', 'iceland', 'norway',
    'germany', 'amsterdam', 'paris', 'rome', 'barcelona', 'madrid',
    'lisbon', 'porto', 'prague', 'berlin', 'budapest', 'vienna', 'krakow',
    'ibiza', 'mallorca', 'majorca', 'tenerife', 'lanzarote', 'marbella',
    'algarve', 'santorini', 'mykonos', 'crete', 'corfu', 'zante', 'bali',
    'thailand', 'japan', 'tokyo', 'vietnam', 'india', 'sri lanka',
    'maldives', 'mexico', 'usa', 'new york', 'nyc', 'vegas', 'miami',
    'florida', 'canada', 'australia', 'scotland', 'ireland', 'dublin',
    'edinburgh', 'cornwall', 'devon', 'wales', 'lake district', 'pakistan',
    'saudi', 'umrah', 'hajj', 'safari', 'kenya', 'cape town',
  ]),

  // ---------------------------------------------------------------- home
  const _Rule(GroupGuess(GroupKind.home), [
    'home',
    'house',
    'household',
    'flat',
    'apartment',
    'flatmates',
    'housemates',
    'roommates',
    'rent',
    'bill',
    'utilities',
    'groceries',
    'student house',
  ]),

  // ---------------------------------------------------------------- dinner
  const _Rule(GroupGuess(GroupKind.couple), [
    'dinner',
    'dinners',
    'lunch',
    'brunch',
    'breakfast',
    'restaurant',
    'meal',
    'supper',
    'date night',
    'curry',
    'pizza',
    'sushi',
    'steak',
    'tapas',
    'foodies',
    'iftar',
  ]),

  // ---------------------------------------------------------------- friends
  const _Rule(GroupGuess(GroupKind.friends), [
    'friends',
    'mates',
    'party',
    'birthday',
    'bday',
    'stag',
    'stag do',
    'hen',
    'hen do',
    'night out',
    'drinks',
    'pub',
    'bbq',
    'barbecue',
    'wedding',
    'christmas',
    'xmas',
    'secret santa',
    'eid',
    'reunion',
    'gang',
    'squad',
    'crew',
    'besties',
  ]),
];

/// Lower-cased with apostrophes dropped and other punctuation (except '-')
/// turned into spaces, so "Tom's 5-a-side!" reads as "toms 5-a-side ".
String _clean(String s) => s
    .toLowerCase()
    .replaceAll(RegExp("['’]"), '')
    .replaceAll(RegExp(r'[^\p{L}\p{N}\- ]', unicode: true), ' ');

final _patterns = [
  for (final r in _rules)
    for (final k in r.keywords)
      (
        r.guess,
        k,
        RegExp(
          '(?<![\\p{L}\\p{N}])${RegExp.escape(k)}s?(?![\\p{L}\\p{N}])',
          unicode: true,
        ),
      ),
];

/// The type the name suggests, or null if nothing in it does. When several
/// match, the word that comes first wins ("Padel then dinner" is Padel); at
/// the same spot the longer phrase wins ("road trip" over "road").
GroupGuess? guessGroupType(String name) {
  final text = _clean(name);
  GroupGuess? best;
  var bestAt = 1 << 30;
  var bestLen = 0;
  for (final (guess, keyword, pattern) in _patterns) {
    final m = pattern.firstMatch(text);
    if (m == null) continue;
    if (m.start < bestAt || (m.start == bestAt && keyword.length > bestLen)) {
      best = guess;
      bestAt = m.start;
      bestLen = keyword.length;
    }
  }
  return best;
}
