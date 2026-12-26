import 'dart:math';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import 'local_prefs.dart';

import 'package:squared_core/squared_core.dart';

import 'booking.dart';
import 'models.dart';
import 'payout.dart';
import 'repository.dart';
import 'settle_view.dart';

/// In-memory sample data so the app can be explored with no backend.
/// All maths goes through squared_core, exactly as it will for real data.
class DemoRepository extends SquaredRepository {
  DemoRepository({String settleCurrency = 'GBP'})
    : _settings = UserSettings(settleCurrency: settleCurrency, auto: true) {
    _seed();
  }

  UserSettings _settings;

  /// Example rates for demo mode only (units per US dollar).
  static final sampleRates = ExchangeRates(
    base: 'USD',
    perBase: {
      'GBP': 0.75,
      'EUR': 0.9,
      'AUD': 1.5,
      'CAD': 1.35,
      'CHF': 0.8,
      'JPY': 150,
      'INR': 85,
      'AED': 3.6725,
      'PKR': 280,
      'SGD': 1.3,
      'NZD': 1.65,
      'SEK': 10,
      'NOK': 10.5,
      'DKK': 6.75,
      'PLN': 3.9,
      'TRY': 40,
      'THB': 33,
      'ZAR': 18,
      'MXN': 18.5,
      'BRL': 5.5,
      'HKD': 7.8,
      'SAR': 3.75,
      'QAR': 3.64,
      'CNY': 7.2,
      'KRW': 1400,
    },
  );

  final _groups = <String, _DemoGroup>{};
  var _nextId = 0;
  String _id(String prefix) => '$prefix-${_nextId++}';

  void _seed() {
    final now = DateTime.now();
    DateTime daysAgo(int d) => now.subtract(Duration(days: d));

    final greece = _DemoGroup(
      'g-greece',
      'Greece Trip',
      GroupKind.trip,
      'GBP',
      daysAgo(4),
      [
        const Member(id: 'me1', name: 'Alex', userId: 'me', isMe: true),
        const Member(id: 'tom1', name: 'Tom', userId: 'tom'),
        const Member(id: 'james1', name: 'James', userId: 'james'),
        const Member(id: 'sarah1', name: 'Sarah'), // not on the app yet
      ],
    );
    greece
      ..startDate = DateTime(
        now.year,
        now.month,
        now.day,
      ).subtract(const Duration(days: 4))
      ..endDate = DateTime(now.year, now.month, now.day)
      ..add(
        _id('e'),
        'Taverna dinner',
        'food',
        Money(9600, 'GBP'),
        {'me1': 9600},
        ['me1', 'tom1', 'james1', 'sarah1'],
        daysAgo(1),
      )
      ..add(
        _id('e'),
        'Airport taxi',
        'transport',
        Money(9600, 'GBP'),
        {'tom1': 9600},
        ['me1', 'tom1', 'james1', 'sarah1'],
        daysAgo(3),
      )
      ..add(
        _id('e'),
        'Boat trip',
        'travel',
        Money(12000, 'EUR'),
        {'sarah1': 12000},
        ['me1', 'tom1', 'sarah1'],
        daysAgo(2),
      )
      ..add(
        _id('e'),
        'Beach umbrellas',
        'general',
        Money(2400, 'GBP'),
        {'tom1': 2400},
        ['me1', 'tom1', 'james1', 'sarah1'],
        daysAgo(2),
      );
    // Tom added this one twice by mistake and deleted it: it shows crossed
    // out in Activity and counts nowhere.
    greece.expenses.last
      ..deletedAt = daysAgo(1)
      ..deletedBy = 'tom1'
      ..deletedNote = 'Added twice by mistake';

    final golf = _DemoGroup(
      'g-golf',
      'Golf Weekend',
      GroupKind.sport,
      'GBP',
      daysAgo(10),
      [
        const Member(id: 'me2', name: 'Alex', userId: 'me', isMe: true),
        const Member(id: 'james2', name: 'James', userId: 'james'),
        const Member(id: 'tom2', name: 'Tom', userId: 'tom'),
        const Member(id: 'ali2', name: 'Ali'),
      ],
    );
    golf.add(
      _id('e'),
      'Green fees',
      'sport',
      Money(8800, 'GBP'),
      {'james2': 8800},
      ['me2', 'james2', 'tom2', 'ali2'],
      daysAgo(6),
    );

    final house = _DemoGroup(
      'g-house',
      'House Bills',
      GroupKind.home,
      'GBP',
      daysAgo(60),
      [
        const Member(id: 'me3', name: 'Alex', userId: 'me', isMe: true),
        const Member(id: 'priya3', name: 'Priya', userId: 'priya'),
        const Member(id: 'sam3', name: 'Sam', userId: 'sam'),
      ],
    );
    house.add(
      _id('e'),
      'Electricity',
      'utilities',
      Money(16500, 'GBP'),
      {'me3': 16500},
      ['me3', 'priya3', 'sam3'],
      daysAgo(9),
    );

    // Fully settled: shows the darker row and can be swiped to archive.
    final party = _DemoGroup(
      'g-party',
      'Christmas Party',
      GroupKind.friends,
      'GBP',
      daysAgo(90),
      [
        const Member(id: 'me4', name: 'Alex', userId: 'me', isMe: true),
        const Member(id: 'priya4', name: 'Priya', userId: 'priya'),
      ],
    );
    party.createdByMe = false; // Priya made it.
    party.add(
      _id('e'),
      'Party food',
      'food',
      Money(6000, 'GBP'),
      {'me4': 6000},
      ['me4', 'priya4'],
      daysAgo(80),
    );
    party.payments.add(
      PaymentItem(
        id: _id('p'),
        from: party.member('priya4'),
        to: party.member('me4'),
        amount: Money(3000, 'GBP'),
        date: daysAgo(75),
      ),
    );

    for (final g in [greece, golf, house, party]) {
      _groups[g.id] = g;
    }
  }

  final _archived = <String>{};
  final _inviteTokens = <String, String>{};

  @override
  Future<void> setGroupDates(
    String groupId,
    DateTime? start,
    DateTime? end,
  ) async {
    _groups[groupId]!
      ..startDate = start
      ..endDate = start == null ? null : end;
    notifyListeners();
  }

  @override
  Future<void> setGroupNotes(String groupId, String notes) async {
    _groups[groupId]!.notes = notes.trim().isEmpty ? null : notes.trim();
    notifyListeners();
  }

  @override
  Future<Uri> inviteLink(String groupId, {bool renew = false}) async {
    if (renew || !_inviteTokens.containsKey(groupId)) {
      _inviteTokens[groupId] = _token();
    }
    return joinUri(_inviteTokens[groupId]!);
  }

  final Map<String, String> _inboxTokens = {};

  @override
  Future<BookingInbox> bookingInbox(
    String groupId, {
    bool renew = false,
  }) async {
    if (renew || !_inboxTokens.containsKey(groupId)) {
      _inboxTokens[groupId] = _token().toLowerCase().substring(0, 10);
    }
    final now = DateTime.now();
    return BookingInbox(
      address: 'demo+${_inboxTokens[groupId]}@inbound.postmarkapp.com',
      imports: [
        EmailImport(
          receivedAt: now.subtract(const Duration(days: 1)),
          status: 'added',
          fromName: 'Chigwell Padelstars',
          subject: 'Court booking confirmed',
        ),
      ],
    );
  }

  @override
  Future<InvitePreview?> previewInvite(String token) async {
    final memberId = _memberTokens[token];
    if (memberId != null) {
      for (final MapEntry(key: groupId, value: g) in _groups.entries) {
        final i = g.members.indexWhere((m) => m.id == memberId);
        if (i < 0) continue;
        return InvitePreview(
          groupId: groupId,
          groupName: g.summary(_archived.contains(groupId)).name,
          memberCount: g.members.length,
          placeholderName: g.members[i].name,
        );
      }
    }
    for (final MapEntry(key: groupId, value: t) in _inviteTokens.entries) {
      if (t != token) continue;
      final g = _groups[groupId];
      if (g == null) return null;
      final s = g.summary(_archived.contains(groupId));
      return InvitePreview(
        groupId: groupId,
        groupName: s.name,
        memberCount: g.members.length,
      );
    }
    return null;
  }

  /// Per-person links: token -> member id.
  final _memberTokens = <String, String>{};

  @override
  Future<List<Member>> invitePlaceholders(String token) async {
    final preview = await previewInvite(token);
    if (preview == null) return const [];
    final only = _memberTokens[token];
    return [
      for (final m in _groups[preview.groupId]!.members)
        if (m.isPlaceholder && (only == null || m.id == only)) m,
    ];
  }

  @override
  Future<String> acceptInvite(String token, {String? claimMemberId}) async {
    final preview = await previewInvite(token);
    if (preview == null) {
      throw StateError('This invite link is invalid or has expired');
    }
    return preview.groupId; // In the demo you are in every group already.
  }

  @override
  Future<Uri> memberInviteLink(String memberId) async {
    for (final MapEntry(key: t, value: id) in _memberTokens.entries) {
      if (id == memberId) return joinUri(t);
    }
    final t = _token();
    _memberTokens[t] = memberId;
    return joinUri(t);
  }

  @override
  Future<Set<String>> invitedMemberIds(String groupId) async =>
      _memberTokens.values.toSet();

  static final _rng = Random.secure();
  static String _token() {
    const chars = 'ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz23456789';
    return List.generate(12, (_) => chars[_rng.nextInt(chars.length)]).join();
  }

  @override
  Future<List<GroupSummary>> loadGroups() async =>
      _groups.values.map((g) => g.summary(_archived.contains(g.id))).toList()
        ..sort((a, b) => b.createdAt.compareTo(a.createdAt));

  @override
  Future<String> createGroup({
    required String name,
    required GroupKind kind,
    Sport? sport,
    required String currency,
    Uint8List? photo,
    DateTime? startDate,
    DateTime? endDate,
  }) async {
    final g = _DemoGroup(
      _id('g'),
      name,
      sport?.kind ?? kind,
      currency,
      DateTime.now(),
      [
        Member(
          id: 'me',
          name: 'Alex',
          userId: 'me',
          isMe: true,
          photo: _myPhoto,
        ),
      ],
    );
    g.startDate = startDate;
    g.endDate = startDate == null ? null : endDate;
    g.sport = sport;
    if (photo != null) g.image = MemoryImage(photo);
    _groups[g.id] = g;
    notifyListeners();
    return g.id;
  }

  @override
  Future<String> addMember(String groupId, String name) async {
    final id = _id('m');
    _groups[groupId]!.members.add(Member(id: id, name: name));
    notifyListeners();
    return id;
  }

  @override
  Future<void> setGroupPhoto(String groupId, Uint8List photo) async {
    _groups[groupId]!.image = MemoryImage(photo);
    notifyListeners();
  }

  // ---------------------------------------------------------------- notifications

  /// When the bell was last cleared. Null: never, so the samples are new.
  DateTime? _bellClearedAt;

  /// Cleared from the list: one by one, and everything before Clear all.
  final _dismissed = <String>{};
  DateTime? _listClearedAt;
  var _notify = const NotifySettings();
  final pushTokens = <String, String>{};

  @override
  Future<List<AppNotification>> loadNotifications() async {
    // Friends' latest expenses stand in for what they did recently.
    final now = DateTime.now();
    final out = <AppNotification>[];
    for (final g in await loadAllGroups()) {
      if (g.summary.hidden) continue;
      final theirs = g.expenses.where((e) => !e.addedByMe && !e.iPaid).take(2);
      for (final (i, e) in theirs.indexed) {
        final at = now.subtract(Duration(hours: 3 + out.length * 5 + i));
        final id = '${g.summary.id}-${e.id}';
        if (_dismissed.contains(id)) continue;
        if (_listClearedAt != null && !at.isAfter(_listClearedAt!)) continue;
        out.add(
          AppNotification(
            id: id,
            kind: 'expense_added',
            groupId: g.summary.id,
            groupName: g.summary.name,
            actorName: e.paidBy,
            at: at,
            description: e.description,
            amount: e.amount,
            unread: _bellClearedAt == null || at.isAfter(_bellClearedAt!),
          ),
        );
      }
    }
    out.sort((a, b) => b.at.compareTo(a.at));
    return out;
  }

  @override
  Future<void> markAllRead() async {
    _bellClearedAt = DateTime.now();
    notifyOnly(['notifications']);
  }

  @override
  Future<void> dismissNotification(String id) async {
    _dismissed.add(id);
    notifyOnly(['notifications']);
  }

  @override
  Future<void> clearNotifications() async {
    _listClearedAt = _bellClearedAt = DateTime.now();
    _dismissed.clear();
    notifyOnly(['notifications']);
  }

  @override
  Future<NotifySettings> loadNotifySettings() async => _notify;

  @override
  Future<void> setNotifySettings({
    bool? expenses,
    bool? payments,
    bool? email,
  }) async {
    _notify = NotifySettings(
      expenses: expenses ?? _notify.expenses,
      payments: payments ?? _notify.payments,
      email: email ?? _notify.email,
    );
    notifyOnly(const []);
  }

  @override
  Future<void> registerPushDevice(String token, String platform) async {
    pushTokens[token] = platform;
  }

  String _myName = 'Alex';
  ImageProvider? _myPhoto;

  String _email = 'alex@example.com';
  String? _phone;
  String? _timeZone;
  String _language = 'en';
  final _blocked = <BlockedPerson>[];

  @override
  Future<MyProfile> loadProfile() async => MyProfile(
    name: _myName,
    email: _email,
    photo: _myPhoto,
    phone: _phone,
    timeZone: _timeZone,
    language: _language,
  );

  @override
  Future<void> updateAccount({
    String? phone,
    bool clearPhone = false,
    String? timeZone,
    bool clearTimeZone = false,
    String? language,
  }) async {
    if (clearPhone) _phone = null;
    if (phone != null) _phone = phone;
    if (clearTimeZone) _timeZone = null;
    if (timeZone != null) _timeZone = timeZone;
    if (language != null) _language = language;
    notifyListeners();
  }

  @override
  Future<void> changeEmail(String email) async {
    // No confirmation step in demo mode.
    _email = email;
    notifyListeners();
  }

  @override
  Future<void> setGroupArchived(String groupId, bool archived) async {
    archived ? _archived.add(groupId) : _archived.remove(groupId);
    notifyListeners();
  }

  @override
  Future<void> archiveGroups(Iterable<String> groupIds) async {
    _archived.addAll(groupIds);
    notifyListeners();
  }

  @override
  Future<void> linkCouple(String groupId, String a, String b) async {
    final g = _groups[groupId]!;
    final taken = {
      for (final c in g.couples) ...[c.$1, c.$2],
    };
    if (a == b || taken.contains(a) || taken.contains(b)) {
      throw StateError('Pick two people who are not in a couple yet.');
    }
    g.couples.add((a, b));
    notifyListeners();
  }

  @override
  Future<void> unlinkCouple(String groupId, String memberId) async {
    _groups[groupId]!.couples.removeWhere(
      (c) => c.$1 == memberId || c.$2 == memberId,
    );
    notifyListeners();
  }

  @override
  Future<void> leaveGroup(String groupId) async {
    // Gone from my account; in real use the others keep it.
    _groups.remove(groupId);
    _archived.remove(groupId);
    notifyListeners();
  }

  @override
  Future<void> unarchiveGroups(Iterable<String> groupIds) async {
    _archived.removeAll(groupIds);
    notifyListeners();
  }

  @override
  Future<void> deleteGroup(String groupId) async {
    _groups.remove(groupId);
    _archived.remove(groupId);
    notifyListeners();
  }

  @override
  Future<List<BlockedPerson>> loadBlocked() async => [..._blocked];

  @override
  Future<void> block(Member member) async {
    final id = member.userId;
    if (id == null || _blocked.any((b) => b.userId == id)) return;
    _blocked.insert(
      0,
      BlockedPerson(userId: id, name: member.name, since: DateTime.now()),
    );
    notifyListeners();
  }

  @override
  Future<void> unblock(String userId) async {
    _blocked.removeWhere((b) => b.userId == userId);
    notifyListeners();
  }

  /// Reports made in demo mode. They go nowhere.
  final reports = <(ReportTarget, ReportReason, String)>[];

  @override
  Future<void> report(
    ReportTarget target,
    ReportReason reason, {
    String details = '',
  }) async => reports.add((target, reason, details));

  @override
  Future<void> updateMyName(String name) async {
    _myName = name;
    notifyListeners();
  }

  @override
  Future<void> setMyPhoto(Uint8List photo) async {
    _myPhoto = MemoryImage(photo);
    for (final g in _groups.values) {
      final i = g.members.indexWhere((m) => m.isMe);
      if (i >= 0) g.members[i] = g.members[i].withPhoto(_myPhoto);
    }
    notifyListeners();
  }

  @override
  Future<void> deleteAccount() async {
    _groups.clear();
    _seed();
    notifyListeners();
  }

  @override
  Future<UserSettings> loadSettings() async => _settings;

  @override
  Future<void> setSettleCurrency(String currency, {bool auto = false}) async {
    _settings = UserSettings(settleCurrency: currency, auto: auto);
    notifyListeners();
  }

  @override
  Future<ExchangeRates?> loadRates() async => sampleRates;

  @override
  Future<SettleView> loadSettleView() async => SettleView(
    currency: _settings.settleCurrency,
    rates: sampleRates,
    sampleRates: true,
    simplify: await LocalPrefs.simplifyDebts(),
  );

  @override
  Future<GroupDetail> loadGroup(String groupId) async =>
      _groups[groupId]!.detail(_archived.contains(groupId));

  @override
  Future<void> addExpense(NewExpense e) async {
    final g = _groups[e.groupId]!;
    g.expenses.add(
      _DemoExpense(
        id: _id('e'),
        description: e.description,
        categoryId: e.categoryId,
        amount: Money(e.amountMinor, e.currency),
        ledger: LedgerExpense(currency: e.currency, paid: e.paid, owed: e.owed),
        date: DateTime.now(),
        notes: e.notes,
        receipt: e.receipt == null ? null : MemoryImage(e.receipt!),
        createdBy: g.meId,
        venue: e.venue,
        booking: e.booking,
        method: e.method,
        inputs: e.inputs,
      ),
    );
    notifyListeners();
  }

  @override
  Future<ExpenseSplit> loadExpenseSplit(
    String groupId,
    String expenseId,
  ) async {
    final e = _groups[groupId]!.expenses.firstWhere((e) => e.id == expenseId);
    return ExpenseSplit(
      expenseId: e.id,
      description: e.description,
      amount: e.amount,
      method: e.method,
      paid: {...e.ledger.paid},
      owed: {...e.ledger.owed},
      inputs: {...e.inputs},
    );
  }

  @override
  Future<void> updateExpenseSplit(
    String groupId,
    String expenseId, {
    required SplitMethod method,
    required Map<String, int> owed,
    Map<String, int> inputs = const {},
  }) async {
    final e = _groups[groupId]!.expenses.firstWhere((e) => e.id == expenseId);
    e.ledger = LedgerExpense(
      currency: e.ledger.currency,
      paid: e.ledger.paid,
      owed: owed,
    );
    e.method = method;
    e.inputs = {...inputs};
    _groups[groupId]!.touchedAt = DateTime.now();
    notifyListeners();
  }

  @override
  Future<void> deleteExpense(
    String groupId,
    String expenseId, {
    String? note,
  }) async {
    final g = _groups[groupId]!;
    final e = g.expenses.firstWhere((e) => e.id == expenseId);
    if (e.createdBy != g.meId) {
      throw StateError('Only the person who added this expense can delete it.');
    }
    e.deletedAt ??= DateTime.now();
    e.deletedBy ??= g.meId;
    final reason = note?.trim();
    if (reason != null && reason.isNotEmpty) e.deletedNote = reason;
    g.touchedAt = DateTime.now();
    notifyListeners();
  }

  @override
  Future<void> recordPayment({
    required String groupId,
    required String fromMemberId,
    required String toMemberId,
    required Money amount,
    PaymentMethod? method,
  }) async {
    _groups[groupId]!.payments.add(
      PaymentItem(
        id: _id('p'),
        from: _groups[groupId]!.member(fromMemberId),
        to: _groups[groupId]!.member(toMemberId),
        amount: amount,
        date: DateTime.now(),
      ),
    );
    notifyListeners();
  }

  // Sample friends' payout details so Settle up has something to show.
  final _payouts = <String, List<PayoutMethod>>{
    'priya': [
      const PayoutMethod.handle(PayoutKind.monzo, 'priyashah'),
      const PayoutMethod.bank(
        accountName: 'Priya Shah',
        sortCode: '040004',
        accountNumber: '12345678',
      ),
    ],
    'tom': [const PayoutMethod.handle(PayoutKind.paypal, 'tomwilson')],
    'james': [const PayoutMethod.handle(PayoutKind.revolut, 'jamesr')],
    'me': [
      const PayoutMethod.handle(PayoutKind.monzo, 'alexsmith'),
      const PayoutMethod.handle(PayoutKind.revolut, 'alexs'),
      const PayoutMethod.handle(PayoutKind.paypal, 'alexsmith'),
    ],
  };

  @override
  Future<List<PayoutMethod>> loadPayoutMethods(String userId) async => [
    ...?_payouts[userId],
  ];

  @override
  Future<List<PayoutMethod>> loadMyPayoutMethods() => loadPayoutMethods('me');

  @override
  Future<void> savePayoutMethod(PayoutMethod method) async {
    final mine = _payouts.putIfAbsent('me', () => []);
    mine.removeWhere((m) => m.kind == method.kind);
    mine.add(method);
    mine.sort((a, b) => a.kind.index.compareTo(b.kind.index));
    notifyListeners();
  }

  @override
  Future<void> removePayoutMethod(PayoutKind kind) async {
    _payouts['me']?.removeWhere((m) => m.kind == kind);
    notifyListeners();
  }
}

class _DemoExpense {
  _DemoExpense({
    required this.id,
    required this.description,
    required this.categoryId,
    required this.amount,
    required this.ledger,
    required this.date,
    this.notes,
    this.receipt,
    String? createdBy,
    this.venue,
    this.booking,
    this.method = SplitMethod.equal,
    this.inputs = const {},
  }) : createdBy = createdBy ?? ledger.paid.keys.first;
  SplitMethod method;
  Map<String, int> inputs;
  final String? notes;
  final Venue? venue;
  final BookingSlot? booking;
  final ImageProvider? receipt;
  final String id;
  final String description;
  final String categoryId;
  final Money amount;
  LedgerExpense<String> ledger;
  final DateTime date;

  /// Member id of who added it (sample data: the first payer).
  final String createdBy;
  DateTime? deletedAt;
  String? deletedBy;
  String? deletedNote;
}

class _DemoGroup {
  _DemoGroup(
    this.id,
    this.name,
    this.kind,
    this.currency,
    this.createdAt,
    List<Member> members,
  ) : members = [...members];
  final String id;
  final DateTime createdAt;
  final String name;
  GroupKind kind;
  Sport? sport;
  final String currency;
  final List<Member> members;
  ImageProvider? image;

  /// Last time an expense was edited or deleted, which counts as activity.
  DateTime? touchedAt;
  DateTime? startDate;
  DateTime? endDate;
  String? notes;

  /// Someone else made it, so I can leave it but not delete it.
  bool createdByMe = true;
  final couples = <(String, String)>[];
  final expenses = <_DemoExpense>[];
  final payments = <PaymentItem>[];

  Member member(String id) {
    final i = members.indexWhere((m) => m.id == id);
    return members[i].withColorSlot(i);
  }

  String get meId => members.firstWhere((m) => m.isMe).id;

  void add(
    String id,
    String description,
    String category,
    Money amount,
    Map<String, int> paid,
    List<String> between,
    DateTime date,
  ) {
    expenses.add(
      _DemoExpense(
        id: id,
        description: description,
        categoryId: category,
        amount: amount,
        ledger: LedgerExpense(
          currency: amount.currency,
          paid: paid,
          owed: splitEqual(amount.minor, between),
        ),
        date: date,
      ),
    );
  }

  Map<String, Map<String, int>> balances() => computeBalances(
    expenses: [
      for (final e in expenses)
        if (e.deletedAt == null) e.ledger,
    ],
    payments: payments.map(
      (p) => LedgerPayment(
        from: p.from.id,
        to: p.to.id,
        amount: p.amount.minor,
        currency: p.amount.currency,
      ),
    ),
  );

  GroupSummary summary([bool archived = false]) => GroupSummary(
    id: id,
    name: name,
    kind: kind,
    sport: sport,
    image: image,
    memberCount: members.length,
    createdAt: createdAt,
    balances: balances(),
    myMemberId: meId,
    archived: archived,
    createdByMe: createdByMe,
    couples: [...couples],
    startDate: startDate,
    endDate: endDate,
    notes: notes,
    lastActivityAt: [
      ?touchedAt,
      for (final e in expenses)
        if (e.deletedAt == null) e.date,
      for (final p in payments) p.date,
    ].fold<DateTime?>(null, (a, b) => a == null || b.isAfter(a) ? b : a),
  );

  GroupDetail detail([bool archived = false]) {
    final sorted = [...expenses]..sort((a, b) => b.date.compareTo(a.date));
    ExpenseItem item(_DemoExpense e) => ExpenseItem(
      id: e.id,
      description: e.description,
      categoryId: e.categoryId,
      amount: e.amount,
      date: e.date,
      paidBy: e.ledger.paid.keys.map((k) => member(k).name).join(' and '),
      payers: [for (final k in e.ledger.paid.keys) member(k)],
      paidMinor: e.ledger.paid,
      owedMinor: e.ledger.owed,
      iPaid: e.ledger.paid.containsKey(meId),
      myShare: Money(
        (e.ledger.paid[meId] ?? 0) - (e.ledger.owed[meId] ?? 0),
        e.amount.currency,
      ),
      peopleCount: e.ledger.owed.length,
      myCost: e.ledger.owed[meId] ?? 0,
      notes: e.notes,
      receipt: e.receipt,
      addedByMe: e.createdBy == meId,
      deletedAt: e.deletedAt,
      deletedBy: e.deletedBy == null
          ? null
          : (e.deletedBy == meId ? 'You' : member(e.deletedBy!).name),
      deletedNote: e.deletedNote,
      venue: e.venue,
      booking: e.booking,
    );
    return GroupDetail(
      summary: summary(archived),
      members: Member.slotted(members),
      defaultCurrency: currency,
      payments: payments.reversed.toList(),
      expenses: [
        for (final e in sorted)
          if (e.deletedAt == null) item(e),
      ],
      deletedExpenses: [
        for (final e in sorted)
          if (e.deletedAt != null) item(e),
      ],
    );
  }
}
