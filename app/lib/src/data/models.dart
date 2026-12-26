import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:squared_core/squared_core.dart';

import '../config.dart';
import 'booking.dart';

/// A person in a group. [userId] is null for placeholders (friends who are
/// not on squareUp365 yet).
class Member {
  const Member({
    required this.id,
    required this.name,
    this.userId,
    this.isMe = false,
    this.colorSlot,
    this.photo,
    this.couple = const [],
  });

  /// Two people who settle together, as one side of a payment. Only made by
  /// [GroupDetail.settleMember]; everywhere else a member is one person.
  /// [id] is the first one's, which is what [GroupSummary.settleBalances]
  /// uses for the pair.
  factory Member.pair(Member a, Member b) => Member(
    id: a.id,
    name: '${a.name} & ${b.name}',
    isMe: a.isMe || b.isMe,
    colorSlot: a.colorSlot,
    couple: [a, b],
  );

  final String id;
  final String name;

  /// Null for a couple too: use [people].
  final String? userId;

  /// Both people of a couple who settle together; empty for one person.
  final List<Member> couple;
  bool get isCouple => couple.isNotEmpty;

  /// The person, or both people of a couple.
  List<Member> get people => isCouple ? couple : [this];

  /// "You", "Sam", "Sam & Alex", or "You & Alex".
  String get youName => !isMe
      ? name
      : !isCouple
      ? 'You'
      : 'You & ${couple.firstWhere((m) => !m.isMe).name}';

  /// "You owe", "Sam & Alex owe", but "Sam owes".
  String get owes => isMe || isCouple ? 'owe' : 'owes';

  /// Says whether two members in different groups are the same person or the
  /// same couple. Null when someone isn't on the app, as they can't be
  /// matched.
  String? get accountKey {
    final ids = [for (final m in people) m.userId];
    return ids.contains(null)
        ? null
        : (ids.nonNulls.toList()..sort()).join('+');
  }

  final bool isMe;

  /// Where this person sits in their group's member list (oldest first).
  /// Picks their colour, so everyone in one group gets a different one.
  /// Null outside a group (then the colour comes from the name).
  final int? colorSlot;

  /// The profile photo this person chose, if any. Shown inside a ring of
  /// their colour so it still matches their expenses.
  final ImageProvider? photo;

  /// Pale background and strong colour for this person: their initials, and
  /// the icons of expenses they paid for.
  (Color, Color) get colors {
    final slot = colorSlot ?? name.codeUnits.fold<int>(0, (a, b) => a + b);
    return _memberColors[slot % _memberColors.length];
  }

  /// The strong one of [colors].
  Color get color => colors.$2;

  Member withColorSlot(int slot) => Member(
    id: id,
    name: name,
    userId: userId,
    isMe: isMe,
    colorSlot: slot,
    photo: photo,
  );

  Member withPhoto(ImageProvider? photo) => Member(
    id: id,
    name: name,
    userId: userId,
    isMe: isMe,
    colorSlot: colorSlot,
    photo: photo,
  );

  /// Gives each member of one group their own colour slot, in list order.
  static List<Member> slotted(List<Member> members) => [
    for (final (i, m) in members.indexed) m.withColorSlot(i),
  ];

  bool get isPlaceholder => userId == null;

  String get initials {
    final parts = name.trim().split(RegExp(r'\s+'))
      ..removeWhere((p) => p.isEmpty);
    if (parts.isEmpty) return '?';
    if (parts.length == 1) return parts.first[0].toUpperCase();
    return (parts.first[0] + parts.last[0]).toUpperCase();
  }
}

/// Pale background and strong colour for each person. Neighbouring entries
/// are far apart in hue, so a group of up to 11 people never shares a colour
/// and small groups get the most different ones.
const _memberColors = <(Color, Color)>[
  (Color(0xFFDDF3EA), Color(0xFF2C7A61)), // green
  (Color(0xFFDBEAFE), Color(0xFF2563EB)), // blue
  (Color(0xFFFFEDD5), Color(0xFFEA580C)), // orange
  (Color(0xFFEDE9FE), Color(0xFF7C3AED)), // purple
  (Color(0xFFFCE7F3), Color(0xFFDB2777)), // pink
  (Color(0xFFCFFAFE), Color(0xFF0E7490)), // teal
  (Color(0xFFFEF3C7), Color(0xFFB45309)), // amber
  (Color(0xFFFEE2E2), Color(0xFFDC2626)), // red
  (Color(0xFFE2E8F0), Color(0xFF475569)), // slate
  (Color(0xFFECFCCB), Color(0xFF4D7C0F)), // lime
  (Color(0xFFF1E4D8), Color(0xFF8B4513)), // brown
];

/// What a group is for. Picks the default cover art and the subtitle
/// ("4 members · Trip").
enum GroupKind {
  trip('Trip', Icons.flight_takeoff_rounded),
  home('Home', Icons.home_rounded),
  // Stored as 'couple' in groups.kind; shown as Dinner.
  couple('Dinner', Icons.restaurant_rounded),
  friends('Friends', Icons.celebration_rounded),
  sport('Sport', Icons.sports_golf_rounded),
  padel('Padel', Icons.sports_tennis_rounded),
  other('Other', Icons.groups_rounded);

  const GroupKind(this.label, this.icon);
  final String label;
  final IconData icon;

  /// Bundled stock photo used as the cover until the group picks its own.
  /// Sources and licences: app/assets/covers/CREDITS.md.
  String get coverAsset => 'assets/covers/$name.jpg';

  /// Category a new expense in this kind of group starts with, until the
  /// description suggests another one or the person picks one.
  String get defaultCategoryId => switch (this) {
    trip => 'travel',
    home => 'utilities',
    couple => 'food',
    sport => 'sport',
    padel => 'padel',
    friends || other => 'general',
  };

  static GroupKind parse(String? name) => GroupKind.values.firstWhere(
    (k) => k.name == name,
    orElse: () => GroupKind.other,
  );

  /// Shown as type chips on New group. Padel is one of the sports under
  /// Sport, so it has no chip of its own.
  static const pickable = [trip, home, couple, friends, sport, other];

  /// Sport and Padel groups both count as Sport.
  bool get isSport => this == sport || this == padel;
}

/// Which sport a Sport group is for. Picks its cover photo and the icon its
/// sport expenses show. Padel groups are stored as [GroupKind.padel] (they
/// have booking features); every other sport is [GroupKind.sport] with the
/// sport kept in groups.image_path as `sport:<name>` (see [stockCoverPath]).
enum Sport {
  padel('Padel', Icons.sports_tennis_rounded),
  football('Football', Icons.sports_soccer_rounded),
  tennis('Tennis', Icons.sports_tennis_rounded),
  golf('Golf', Icons.sports_golf_rounded),
  running('Running', Icons.directions_run_rounded),
  gym('Gym', Icons.fitness_center_rounded),
  cycling('Cycling', Icons.directions_bike_rounded),
  skiing('Skiing', Icons.downhill_skiing_rounded),
  baseball('Baseball', Icons.sports_baseball_rounded),
  basketball('Basketball', Icons.sports_basketball_rounded),
  swimming('Swimming', Icons.pool_rounded),
  cricket('Cricket', Icons.sports_cricket_rounded),
  other('Other sport', Icons.sports_rounded);

  const Sport(this.label, this.icon);
  final String label;
  final IconData icon;

  /// Bundled cover photo. Golf and Padel reuse the original Sport and Padel
  /// covers. Credits: assets/COVER_CREDITS.md.
  String get coverAsset => switch (this) {
    padel => GroupKind.padel.coverAsset,
    golf => GroupKind.sport.coverAsset,
    _ => 'assets/covers/sports/$name.jpg',
  };

  GroupKind get kind => this == padel ? GroupKind.padel : GroupKind.sport;

  static Sport? parse(String? name) =>
      Sport.values.where((s) => s.name == name).firstOrNull;
}

/// groups.image_path value for a group showing a bundled sport cover rather
/// than an uploaded photo. Saves the sport without a schema change.
String stockCoverPath(Sport sport) => 'sport:${sport.name}';

/// The sport saved by [stockCoverPath], or null for an uploaded photo.
Sport? sportFromImagePath(String? path) =>
    path != null && path.startsWith('sport:')
    ? Sport.parse(path.substring(6))
    : null;

/// Card on the Home screen.
class GroupSummary {
  const GroupSummary({
    required this.id,
    required this.name,
    this.kind = GroupKind.other,
    this.image,
    required this.memberCount,
    required this.createdAt,
    required this.balances,
    required this.myMemberId,
    this.archived = false,
    this.startDate,
    this.endDate,
    this.notes,
    this.lastActivityAt,
    this._sport,
    this.createdByMe = true,
    this.couples = const [],
  });

  /// Pairs of member ids who settle up as one ("Settle together").
  final List<(String, String)> couples;

  /// I made this group (so I own it). Others can only leave it.
  final bool createdByMe;

  final Sport? _sport;

  /// The sport of a Sport or Padel group. Null for other types, and for
  /// Sport groups made before sports could be picked (they keep the golf
  /// cover).
  Sport? get sport => switch (kind) {
    GroupKind.padel => Sport.padel,
    GroupKind.sport => _sport,
    _ => null,
  };

  /// "Sport" for every sport group (Padel too), else the type ("Trip").
  String get typeLabel => kind.isSport ? GroupKind.sport.label : kind.label;
  IconData get typeIcon => sport?.icon ?? kind.icon;

  /// When an expense was last added, edited or deleted, or a payment was
  /// recorded (so a group that has just been settled comes up), or when the
  /// group was made if nothing has happened yet. Groups are listed newest activity first.
  DateTime get lastActivity => lastActivityAt ?? createdAt;

  /// Null until something is added.
  final DateTime? lastActivityAt;

  /// Optional dates the group is for, e.g. a trip. [endDate] may be null for
  /// a single day.
  final DateTime? startDate;
  final DateTime? endDate;

  /// Free text anyone in the group can edit (flight times, address...).
  final String? notes;

  final String id;
  final String name;

  /// I archived it. Only hides it from my own Groups list.
  final bool archived;

  final GroupKind kind;

  /// Cover photo the group chose. Null shows illustrated art for [kind].
  final ImageProvider? image;
  final int memberCount;
  final DateTime createdAt;

  /// Every member's net balance, by original currency then member id.
  final Map<String, Map<String, int>> balances;
  final String? myMemberId;

  /// The couple a member is in, if any.
  (String, String)? coupleOf(String memberId) =>
      couples.where((c) => c.$1 == memberId || c.$2 == memberId).firstOrNull;

  /// The id a member settles under: the first one's for a couple.
  String settleId(String memberId) => coupleOf(memberId)?.$1 ?? memberId;

  /// Amounts by member id, with each couple's added together.
  Map<String, int> joined(Map<String, int> byMember) {
    if (couples.isEmpty) return byMember;
    final out = <String, int>{};
    byMember.forEach((id, v) {
      final unit = settleId(id);
      out[unit] = (out[unit] ?? 0) + v;
    });
    return out;
  }

  /// [balances] for settling up: a couple counts as one. What the two owe
  /// each other cancels out, so it never shows while they are linked.
  Map<String, Map<String, int>> get settleBalances => couples.isEmpty
      ? balances
      : {for (final e in balances.entries) e.key: joined(e.value)};

  /// Nobody has anything to settle in any currency.
  bool get allSquare => settleBalances.values.every(
    (byMember) => byMember.values.every((v) => v == 0),
  );

  /// I'm square in every currency but someone else still owes. Shown as
  /// "you're settled" with what's outstanding; it can't be archived until
  /// everyone has paid.
  bool get iAmSquare => myMemberId != null && myBalances.isEmpty && !allSquare;

  /// Archived and still settled. Hidden from the normal lists; a new
  /// expense brings it back by itself.
  bool get hidden => archived && allSquare;

  /// What the group owes me (positive) or I owe (negative), in each original
  /// currency. Non-zero entries only. In a couple, the two of us together.
  List<Money> get myBalances {
    final me = myMemberId == null ? null : settleId(myMemberId!);
    return [
      if (me != null)
        for (final e in settleBalances.entries)
          if ((e.value[me] ?? 0) != 0) Money(e.value[me]!, e.key),
    ];
  }
}

class ExpenseItem {
  const ExpenseItem({
    required this.id,
    required this.description,
    required this.categoryId,
    required this.amount,
    required this.date,
    required this.paidBy,
    required this.myShare,
    required this.iPaid,
    this.payers = const [],
    this.peopleCount = 0,
    this.notes,
    this.receipt,
    int? myCost,
    this.addedByMe = false,
    this.deletedAt,
    this.deletedBy,
    this.deletedNote,
    this.venue,
    this.booking,
    this.paidMinor = const {},
    this.owedMinor = const {},
  }) : myCost = myCost ?? 0;

  /// Who paid how much, by member id, in minor units of [amount].
  final Map<String, int> paidMinor;

  /// Each member's share, by member id, in minor units of [amount].
  final Map<String, int> owedMinor;

  final String id;
  final String description;
  final String categoryId;
  final Money amount;
  final DateTime date;

  /// Display text, e.g. "Tom" or "Tom and Sarah".
  final String paidBy;

  /// My effect on this expense: positive if I lent, negative if I borrowed.
  final Money myShare;
  final bool iPaid;

  /// Who paid, in the group's member list. The first one colours the icon.
  final List<Member> payers;

  /// How many people share the cost.
  final int peopleCount;

  /// My part of the cost (what I owe for it, whoever paid), minor units.
  final int myCost;
  final String? notes;
  final ImageProvider? receipt;

  /// I added this expense, so I'm the one who can delete it.
  final bool addedByMe;

  /// Set once the person who added it deleted it. A deleted expense is kept
  /// for the Activity tab but counts nowhere.
  final DateTime? deletedAt;

  /// Who deleted it, for display ("You" or their name).
  final String? deletedBy;

  /// Optional reason given when deleting.
  final String? deletedNote;

  /// Padel court bookings: where and when.
  final Venue? venue;
  final BookingSlot? booking;

  bool get isDeleted => deletedAt != null;

  /// Icon colour: the colour of whoever paid, so it matches their initials.
  Color colorOr(Color fallback) =>
      payers.isEmpty ? fallback : payers.first.color;
}

class PaymentItem {
  const PaymentItem({
    required this.id,
    required this.from,
    required this.to,
    required this.amount,
    required this.date,
  });

  final String id;
  final Member from;
  final Member to;
  final Money amount;
  final DateTime date;
}

class GroupDetail {
  const GroupDetail({
    required this.summary,
    required this.members,
    required this.expenses,
    required this.payments,
    required this.defaultCurrency,
    this.deletedExpenses = const [],
  });

  final GroupSummary summary;
  final List<Member> members;

  /// Live expenses only. Everything that adds up money uses this list.
  final List<ExpenseItem> expenses;

  /// Deleted expenses, newest first. Shown crossed out in Activity only.
  final List<ExpenseItem> deletedExpenses;
  final List<PaymentItem> payments;

  /// Net balance by currency, then member id.
  Map<String, Map<String, int>> get balances => summary.balances;
  final String defaultCurrency;

  Member member(String id) => members.firstWhere((m) => m.id == id);

  /// Who settles under [id]: that person, or the couple they're in.
  Member settleMember(String id) {
    final c = summary.coupleOf(id);
    return c == null ? member(id) : Member.pair(member(c.$1), member(c.$2));
  }

  /// Everyone who settles up here, with each couple as one.
  List<Member> get settleMembers => [
    for (final m in members)
      if (summary.settleId(m.id) == m.id) settleMember(m.id),
  ];

  /// Which person a payment by (or to) [id] is saved under. For a couple:
  /// me if I'm in it, otherwise whichever of them owes (or is owed) most.
  String recordId(String id, String currency, {required bool pays}) {
    final m = settleMember(id);
    if (!m.isCouple) return id;
    for (final p in m.people) {
      if (p.isMe) return p.id;
    }
    final b = balances[currency] ?? const <String, int>{};
    final [x, y] = [for (final p in m.people) b[p.id] ?? 0];
    return (pays ? y < x : y > x) ? m.people[1].id : m.people[0].id;
  }

  Member? get me => members.where((m) => m.isMe).firstOrNull;

  /// Who owes whom straight from the bills, per currency (not simplified).
  /// A couple who settle together count as one.
  Map<String, List<Transfer<String>>> get directDebts =>
      _groupDirectDebts(this);

  /// Something was spent and everyone is back to zero. Only these groups can
  /// be archived. A brand-new empty group is not "settled".
  bool get isSettled =>
      (expenses.isNotEmpty || payments.isNotEmpty) && summary.allSquare;

  /// Nobody else on squareUp365 is in this group (friends added by name don't
  /// count), so deleting it takes nothing away from anyone.
  bool get onlyMe => members.every((m) => m.isMe || m.userId == null);
}

/// What the Add Expense screen sends to the repository. Amounts are minor
/// units and already split with the rounding rule.
class NewExpense {
  const NewExpense({
    required this.groupId,
    required this.description,
    required this.currency,
    required this.amountMinor,
    required this.method,
    required this.categoryId,
    required this.paid,
    required this.owed,
    this.notes,
    this.inputs = const {},
    this.receipt,
    this.venue,
    this.booking,
  });

  final String groupId;
  final String description;
  final String currency;
  final int amountMinor;
  final SplitMethod method;
  final String categoryId;
  final Map<String, int> paid;
  final Map<String, int> owed;
  final String? notes;

  /// The numbers the person typed per member (basis points or shares), kept
  /// so the split can be edited later.
  final Map<String, int> inputs;

  /// Receipt photo (JPEG bytes), uploaded with the expense.
  final Uint8List? receipt;

  /// Padel court bookings: where and when.
  final Venue? venue;
  final BookingSlot? booking;
}

/// A line in the Activity tab.
class ActivityEntry {
  const ActivityEntry({
    required this.groupId,
    required this.groupName,
    required this.title,
    required this.subtitle,
    required this.date,
    required this.icon,
    required this.color,
    this.effect,
    this.amount,
    this.search = '',
    this.deletedBy,
    this.deletedAt,
    this.deletedNote,
  });

  /// Set for a deleted expense: shown crossed out, with who deleted it.
  final String? deletedBy;
  final DateTime? deletedAt;
  final String? deletedNote;
  bool get isDeleted => deletedAt != null;

  /// Extra words to match when searching (category, notes).
  final String search;
  final String groupId;
  final String groupName;
  final String title;
  final String subtitle;
  final DateTime date;
  final IconData icon;
  final Color color;

  /// My effect (positive = I lent / was paid). Null if not involved.
  final Money? effect;
  final Money? amount;
}

class Category {
  const Category(this.id, this.name, this.icon, this.color);
  final String id;
  final String name;
  final IconData icon;

  /// Icon colour; the tile behind it is a pale tint of it.
  final Color color;
}

/// The signed-in person, for the Profile tab.
class MyProfile {
  const MyProfile({
    required this.name,
    this.email,
    this.pendingEmail,
    this.photo,
    this.phone,
    this.timeZone,
    this.language = 'en',
  });
  final String name;
  final String? email;

  /// A new address waiting for its confirmation link to be opened.
  final String? pendingEmail;
  final ImageProvider? photo;

  /// International format, e.g. +447700900123. Not verified yet.
  final String? phone;

  /// IANA name such as Europe/London. Null follows the phone.
  final String? timeZone;

  /// For emails and notifications, e.g. "en".
  final String language;
}

/// The web link that lets someone join a group.
Uri joinUri(String token) =>
    Uri.parse('${AppConfig.inviteBaseUrl}/join/$token');

/// What an invite link leads to, shown before joining.
class InvitePreview {
  const InvitePreview({
    required this.groupId,
    required this.groupName,
    required this.memberCount,
    this.placeholderName,
  });

  final String groupId;
  final String groupName;
  final int memberCount;

  /// Set when the link was made for one person ("Join as Sarah").
  final String? placeholderName;
}

/// Why something is being reported. The names are saved as they are, so the
/// database checks for this same list.
enum ReportReason {
  harassment('Harassment or bullying'),
  offensive('Offensive or inappropriate content'),
  scam('Scam or fraud'),
  impersonation('Pretending to be someone else'),
  spam('Spam'),
  other('Something else');

  const ReportReason(this.label);
  final String label;
}

enum ReportKind { person, expense, group }

/// What is being reported: someone in a group, an expense, or the group.
class ReportTarget {
  ReportTarget.person(this.groupId, Member this.member)
    : kind = ReportKind.person,
      id = member.id,
      name = member.name;

  ReportTarget.expense(this.groupId, ExpenseItem expense)
    : kind = ReportKind.expense,
      id = expense.id,
      name = expense.description,
      member = null;

  ReportTarget.group(GroupSummary group)
    : kind = ReportKind.group,
      groupId = group.id,
      id = group.id,
      name = group.name,
      member = null;

  final ReportKind kind;
  final String groupId;

  /// The member, expense or group id.
  final String id;
  final String name;

  /// The person, when reporting someone (so they can be blocked too).
  final Member? member;
}

/// Someone I blocked.
class BlockedPerson {
  const BlockedPerson({
    required this.userId,
    required this.name,
    required this.since,
  });
  final String userId;
  final String name;
  final DateTime since;
}

/// The person's account settings.
class UserSettings {
  const UserSettings({required this.settleCurrency, required this.auto});

  /// Currency balances are shown and settled in.
  final String settleCurrency;

  /// True while it follows the device's country rather than a manual choice.
  final bool auto;
}

/// Mirrors the categories seeded in the database migration.
const categories = <Category>[
  Category('general', 'General', Icons.receipt_long_rounded, Color(0xFF64748B)),
  Category('food', 'Food & drink', Icons.restaurant_rounded, Color(0xFF3B82F6)),
  Category(
    'groceries',
    'Groceries',
    Icons.shopping_cart_rounded,
    Color(0xFF10B981),
  ),
  Category(
    'transport',
    'Transport',
    Icons.local_taxi_rounded,
    Color(0xFFF59E0B),
  ),
  Category(
    'accommodation',
    'Accommodation',
    Icons.hotel_rounded,
    Color(0xFF22A06B),
  ),
  Category(
    'entertainment',
    'Entertainment',
    Icons.local_activity_rounded,
    Color(0xFFEC4899),
  ),
  Category(
    'utilities',
    'Bills & utilities',
    Icons.lightbulb_rounded,
    Color(0xFFEAB308),
  ),
  Category('rent', 'Rent', Icons.home_rounded, Color(0xFF8B5CF6)),
  Category(
    'shopping',
    'Shopping',
    Icons.shopping_bag_rounded,
    Color(0xFFF97316),
  ),
  Category('travel', 'Travel', Icons.flight_rounded, Color(0xFF6D63F0)),
  Category('sport', 'Sport', Icons.sports_golf_rounded, Color(0xFF16A34A)),
  Category('padel', 'Padel', Icons.sports_tennis_rounded, Color(0xFF65A30D)),
  Category('gifts', 'Gifts', Icons.card_giftcard_rounded, Color(0xFFE11D48)),
  Category('other', 'Other', Icons.more_horiz_rounded, Color(0xFF6B7280)),
];

Category categoryById(String id) =>
    categories.firstWhere((c) => c.id == id, orElse: () => categories.first);

/// Something another member did in one of my groups, for the bell.
/// Mirrors a row of the server's activity table; my own changes are left
/// out.
class AppNotification {
  const AppNotification({
    required this.id,
    required this.kind,
    required this.groupId,
    required this.groupName,
    required this.actorName,
    required this.at,
    this.description,
    this.amount,
    this.otherName,
    this.unread = false,
  });

  final String id;

  /// expense_added, expense_updated, expense_deleted, expense_restored,
  /// payment_added, payment_deleted, member_joined or placeholder_claimed.
  final String kind;
  final String groupId;
  final String groupName;

  /// Who did it.
  final String actorName;
  final DateTime at;

  /// The expense's description (expenses only).
  final String? description;
  final Money? amount;

  /// The person paid (payments) or the person who joined (members).
  final String? otherName;

  /// Newer than the last time I cleared the bell.
  final bool unread;

  /// The kinds that show on the bell and send a push. Same list as
  /// public.notification_kinds() on the server.
  static const kinds = {
    'expense_added',
    'expense_updated',
    'expense_deleted',
    'expense_restored',
    'payment_added',
    'payment_deleted',
    'member_joined',
    'placeholder_claimed',
  };

  bool get isExpense => kind.startsWith('expense_');
  bool get isPayment => kind.startsWith('payment_');

  /// One line, e.g. "Sam added Court booking (£40.00)". Same wording as the
  /// push the server sends.
  String get message {
    final what = description == null || description!.isEmpty
        ? 'an expense'
        : description!;
    final cost = amount == null ? '' : ' (${amount!.format()})';
    return switch (kind) {
      'expense_added' => '$actorName added $what$cost',
      'expense_updated' => '$actorName edited $what$cost',
      'expense_deleted' => '$actorName deleted $what$cost',
      'expense_restored' => '$actorName restored $what$cost',
      'payment_added' =>
        '$actorName recorded a payment to ${otherName ?? 'someone'}$cost',
      'payment_deleted' => '$actorName removed a payment$cost',
      'member_joined' || 'placeholder_claimed' => '$actorName joined the group',
      _ => '$actorName made a change',
    };
  }

  AppNotification read() => AppNotification(
    id: id,
    kind: kind,
    groupId: groupId,
    groupName: groupName,
    actorName: actorName,
    at: at,
    description: description,
    amount: amount,
    otherName: otherName,
  );
}

/// Which pushes I want. Kept on my profile so the server can check it.
class NotifySettings {
  const NotifySettings({
    this.expenses = true,
    this.payments = true,
    this.email = true,
  });
  final bool expenses;
  final bool payments;

  /// Settle-up breakdowns and settle reminders by email too.
  final bool email;
}

/// My private forwarding address for a group: booking emails sent to it are
/// added to the group as expenses paid by me.
class BookingInbox {
  const BookingInbox({
    required this.address,
    this.gmailCode,
    this.gmailLink,
    this.gmailCodeAt,
    this.lastEmailAt,
    this.imports = const [],
  });

  /// Null until the email service is set up on the server.
  final String? address;

  /// Gmail's code for confirming a new forwarding address, once it arrives.
  final String? gmailCode;
  final String? gmailLink;
  final DateTime? gmailCodeAt;
  final DateTime? lastEmailAt;

  /// What arrived lately, newest first.
  final List<EmailImport> imports;
}

/// One email that arrived at a [BookingInbox], and what became of it.
class EmailImport {
  const EmailImport({
    required this.receivedAt,
    required this.status,
    this.fromName,
    this.subject,
    this.detail,
    this.expenseId,
  });

  final DateTime receivedAt;

  /// added, duplicate, unreadable, gmail_code, rejected, cancelled or
  /// no_match (a cancellation for a booking that isn't there).
  final String status;
  final String? fromName;
  final String? subject;
  final String? detail;
  final String? expenseId;
}

/// Who an expense is split between and how, for editing the split.
class ExpenseSplit {
  const ExpenseSplit({
    required this.expenseId,
    required this.description,
    required this.amount,
    required this.method,
    required this.paid,
    required this.owed,
    this.inputs = const {},
  });

  final String expenseId;
  final String description;
  final Money amount;
  final SplitMethod method;

  /// Member id → amount paid / owed, minor units.
  final Map<String, int> paid;
  final Map<String, int> owed;

  /// Basis points (percentage) or shares per member, as typed.
  final Map<String, int> inputs;
}

Map<String, List<Transfer<String>>> _groupDirectDebts(GroupDetail g) =>
    directDebts(
      expenses: [
        for (final e in g.expenses)
          if (e.paidMinor.isNotEmpty && e.owedMinor.isNotEmpty)
            LedgerExpense(
              currency: e.amount.currency,
              paid: g.summary.joined(e.paidMinor),
              owed: g.summary.joined(e.owedMinor),
            ),
      ],
      payments: [
        for (final p in g.payments)
          if (p.amount.minor > 0 &&
              g.summary.settleId(p.from.id) != g.summary.settleId(p.to.id))
            LedgerPayment(
              from: g.summary.settleId(p.from.id),
              to: g.summary.settleId(p.to.id),
              amount: p.amount.minor,
              currency: p.amount.currency,
            ),
      ],
    );
