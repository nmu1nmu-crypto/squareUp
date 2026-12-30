import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show listEquals;
import 'package:http/http.dart' show ClientException;
import 'package:material_ui/material_ui.dart';
import 'package:squared_core/squared_core.dart';

import 'expense_icons.dart';
import 'local_prefs.dart';
import 'models.dart';
import 'payout.dart';
import 'settle_explain.dart';
import 'settle_view.dart';

export 'settle_explain.dart' show SettleNotice;

/// Everything the screens need from the backend. Two implementations:
/// DemoRepository (sample data, no network) and SupabaseRepository.
///
/// Listeners are notified after any write so open screens can reload.
///
/// Reads can be kept for a short while with [remember], so the tabs and
/// screens that all want the same data share one trip to the server. Any
/// write (anything that notifies listeners) forgets everything kept.
abstract class SquaredRepository extends ChangeNotifier {
  /// How long a read is reused before it is fetched again.
  static const keepFor = Duration(seconds: 30);

  final _kept = <String, _Kept>{};

  /// Runs [load] once and hands the same answer to everyone who asks for
  /// [key] in the next [keepFor], including callers who ask while it is
  /// still loading. A failed load is not kept.
  @protected
  Future<T> remember<T>(String key, Future<T> Function() load) {
    final hit = _kept[key];
    if (hit != null && hit.fresh) return hit.future as Future<T>;
    final kept = _Kept(
      load(),
      last: hit?.value ?? hit?.last,
      lastAt: hit?.arrivedAt,
    );
    _kept[key] = kept;
    kept.future.then(
      (value) {
        kept.value = value;
        kept.last = null;
      },
      onError: (Object _) {
        // Tried again next time, still with the last answer to show.
        kept.expired = true;
        if (kept.last == null && identical(_kept[key], kept)) {
          _kept.remove(key);
        }
      },
    );
    return kept.future as Future<T>;
  }

  /// The answer kept for [key], if it has arrived and is still fresh.
  @protected
  T? peek<T>(String key) {
    final hit = _kept[key];
    if (hit == null || !hit.fresh) return null;
    final value = hit.value;
    return value is T ? value : null;
  }

  /// The latest answer that arrived for [key], however old, for a screen to
  /// show while a new one loads. Null after a write, so nobody ever sees
  /// their own change missing.
  T? _latest<T>(String key) {
    final hit = _kept[key];
    final value = hit?.value ?? hit?.last;
    return value is T ? value : null;
  }

  /// Puts back an answer from an earlier run of the app, to show until the
  /// first real one arrives. Never replaces an answer from this run.
  @protected
  void keepSaved(String key, Object value, DateTime at) =>
      _kept.putIfAbsent(key, () => _Kept.saved(value, at));

  /// When the groups on screen are from, while the server can't be reached.
  /// Null when they are up to date.
  final showingSavedFrom = ValueNotifier<DateTime?>(null);

  /// Whether [error] means the server couldn't be reached, rather than that
  /// it said no.
  @protected
  bool isNoSignal(Object error) =>
      error is ClientException || error is TimeoutException;

  /// [load], or without signal the last answer there was. For showing only:
  /// anything that acts on the figures uses the plain loads.
  Future<T> _orLast<T extends Object>(
    Future<T> Function() load,
    T? Function() last,
  ) async {
    try {
      return await load();
    } catch (e) {
      final saved = isNoSignal(e) ? last() : null;
      if (saved == null) rethrow;
      return saved;
    }
  }

  /// [loadAllGroups] for a screen that only shows them (see [_orLast]).
  Future<List<GroupDetail>> showAllGroups() => _orLast(() async {
    final groups = await loadAllGroups();
    showingSavedFrom.value = null;
    return groups;
  }, _lastGroups);

  List<GroupDetail>? _lastGroups() {
    final groups = loadedAllGroups;
    if (groups != null) {
      showingSavedFrom.value = _kept['all-groups']?.arrivedAt;
    }
    return groups;
  }

  /// [loadGroup] for a screen that only shows it (see [_orLast]).
  Future<GroupDetail> showGroup(String groupId) =>
      _orLast(() => loadGroup(groupId), () {
        final group = loadedGroup(groupId);
        if (group != null && _lastGroups() == null) {
          showingSavedFrom.value = _kept['group:$groupId']?.arrivedAt;
        }
        return group;
      });

  Future<SettleView> showSettleView() =>
      _orLast(loadSettleView, () => loadedSettleView);

  Future<MyProfile> showProfile() => _orLast(loadProfile, () => loadedProfile);

  Future<UserSettings> showSettings() =>
      _orLast(loadSettings, () => loadedSettings);

  Future<List<ActivityEntry>> showActivity() => _orLast(loadActivity, () {
    _lastGroups();
    return loadedActivity;
  });

  /// Has everything read again and tells open screens to reload, for example
  /// when the app comes back to the front. Screens opened meanwhile show the
  /// last answer until the new one arrives.
  void refresh() {
    for (final k in _kept.values) {
      k.expired = true;
    }
    _sparing = true;
    try {
      notifyListeners();
    } finally {
      _sparing = false;
    }
  }

  /// Forgets everything kept without telling anyone.
  @protected
  void clearKept() => _kept.clear();

  @override
  void notifyListeners() {
    if (!_sparing) _kept.clear();
    super.notifyListeners();
  }

  bool _sparing = false;

  /// Forgets only [keys] and tells open screens to reload. Everything else
  /// kept is reused, so a small change (like clearing the bell) doesn't
  /// reload every group.
  @protected
  void notifyOnly(Iterable<String> keys) {
    for (final k in keys) {
      _kept.remove(k);
    }
    _sparing = true;
    try {
      notifyListeners();
    } finally {
      _sparing = false;
    }
  }

  /// The group if it was loaded before, so a screen can show it straight
  /// away without a loading spinner. It may be out of date: show it only
  /// while [loadGroup] fetches the current one.
  GroupDetail? loadedGroup(String groupId) =>
      freshGroup(groupId) ??
      _latest<List<GroupDetail>>('all-groups')
          ?.where((g) => g.summary.id == groupId)
          .firstOrNull ??
      _latest<GroupDetail>('group:$groupId');

  /// The group if it was loaded in the last [keepFor].
  @protected
  GroupDetail? freshGroup(String groupId) =>
      peek<GroupDetail>('group:$groupId') ??
      peek<List<GroupDetail>>('all-groups')
          ?.where((g) => g.summary.id == groupId)
          .firstOrNull;

  /// The settle view if it was loaded before (see [loadedGroup]).
  SettleView? get loadedSettleView => _latest<SettleView>('settle-view');

  /// My profile if it was loaded before (see [loadedGroup]).
  MyProfile? get loadedProfile => _latest<MyProfile>('profile');

  /// My settings if they were loaded before (see [loadedGroup]).
  UserSettings? get loadedSettings => _latest<UserSettings>('settings');

  /// My activity if it, or all my groups, were loaded before (see
  /// [loadedGroup]).
  List<ActivityEntry>? get loadedActivity {
    final ready = _latest<List<ActivityEntry>>('activity');
    final groups = ready == null ? loadedAllGroups : null;
    return groups == null ? ready : _activityOf(groups);
  }

  /// All my groups if they were loaded before (see [loadedGroup]).
  List<GroupDetail>? get loadedAllGroups =>
      _latest<List<GroupDetail>>('all-groups');

  /// The account pins are saved to, or null to keep them on this device only.
  @protected
  String? get pinAccount => null;

  /// The account's pins, or null when it has never saved any.
  @protected
  Future<List<String>?> fetchPins() async => null;

  @protected
  Future<void> savePins(List<String> ids) async {}

  List<String>? _pinned;
  String? _pinnedAccount;

  /// Counts changes made here, so a slower answer from the server can't undo
  /// a newer one.
  int _pinChanges = 0;

  /// Saves go one after another, so the last change is the one that stays.
  Future<void> _pinSaves = Future.value();

  /// Groups pinned to the top, in the order I put them. Saved to my account,
  /// with a copy on this device for when the server can't be reached.
  Future<List<String>> pinnedGroups() async {
    await remember<void>('pins', _loadPins);
    return loadedPinnedGroups ?? const [];
  }

  Future<void> _loadPins() async {
    await readDevicePins();
    try {
      // Pins only change the order, so don't hold the screen up for long.
      await _syncPins().timeout(const Duration(seconds: 5));
    } catch (_) {
      // No signal: this device's copy will do.
    }
  }

  /// The pins saved on this device, for the account signed in.
  @protected
  Future<void> readDevicePins() async {
    final account = pinAccount;
    if (loadedPinnedGroups != null) return;
    final ids = await LocalPrefs.pinnedGroups(account);
    // Pins saved before the tip existed also count as having used it.
    final used = ids.isNotEmpty || await LocalPrefs.pinUsed();
    if (account != pinAccount || loadedPinnedGroups != null) return;
    _pinned = ids;
    _pinnedAccount = account;
    _pinUsed = used;
  }

  /// Brings this device and the account in line.
  Future<void> _syncPins() async {
    final account = pinAccount;
    if (account == null) return;
    await _pinSaves;
    final changes = _pinChanges;
    final saved = await fetchPins();
    final joined = await LocalPrefs.pinsJoined(account);
    final unsaved = await LocalPrefs.pinsUnsaved(account);
    final here = loadedPinnedGroups;
    if (here == null || account != pinAccount || changes != _pinChanges) {
      return;
    }
    final next = saved == null || (joined && unsaved)
        ? here
        : joined
        ? saved
        // First time on this device: keep the pins from both.
        : [...saved, ...here.where((id) => !saved.contains(id))];
    _pinned = List.unmodifiable(next);
    if (saved != null) _pinUsed = true;
    await LocalPrefs.setPinnedGroups(next, account);
    if (listEquals(next, saved) || (saved == null && next.isEmpty)) {
      await LocalPrefs.setPinsUnsaved(account, false);
    } else {
      await LocalPrefs.setPinsUnsaved(account, true);
      await _queuePinSave(account);
    }
    // A pin made meanwhile still has to be combined on the next load.
    if (changes == _pinChanges) await LocalPrefs.setPinsJoined(account);
  }

  /// Sends the pins as they are when its turn comes. If that fails they stay
  /// marked as unsaved, and the next load sends them again.
  Future<void> _queuePinSave(String account) =>
      _pinSaves = _pinSaves.then((_) async {
        final ids = loadedPinnedGroups;
        if (ids == null || account != pinAccount) return;
        final changes = _pinChanges;
        try {
          await savePins(ids);
          if (changes == _pinChanges) {
            await LocalPrefs.setPinsUnsaved(account, false);
          }
        } catch (_) {}
      });

  bool _pinUsed = false;

  /// Show "Swipe right to pin" until I pin a group for the first time.
  bool get showPinHint => loadedPinnedGroups?.isEmpty == true && !_pinUsed;

  /// The pinned groups if already read, so screens can sort straight away.
  List<String>? get loadedPinnedGroups =>
      _pinnedAccount == pinAccount ? _pinned : null;

  /// Saves a new pinned order and redraws the lists, without reloading any
  /// groups from the server.
  Future<void> setPinnedGroups(List<String> ids) async {
    final account = pinAccount;
    _pinned = List.unmodifiable(ids);
    _pinnedAccount = account;
    _pinChanges++;
    final firstPin = ids.isNotEmpty && !_pinUsed;
    if (firstPin) _pinUsed = true;
    notifyOnly(const []);
    await LocalPrefs.setPinnedGroups(ids, account);
    if (firstPin) await LocalPrefs.setPinUsed();
    if (account == null) return;
    await LocalPrefs.setPinsUnsaved(account, true);
    // Until this device has seen the account's pins, saving would wipe the
    // ones made elsewhere. The next load combines them instead.
    if (await LocalPrefs.pinsJoined(account)) await _queuePinSave(account);
  }

  Future<void> setPinned(String groupId, bool pinned) async {
    // Straight away when the list is on screen, not after a refresh.
    final now = [...loadedPinnedGroups ?? await pinnedGroups()]
      ..remove(groupId);
    // A newly pinned group goes to the very top.
    await setPinnedGroups(pinned ? [groupId, ...now] : now);
  }

  /// Groups I'm in, newest first.
  Future<List<GroupSummary>> loadGroups();
  Future<GroupDetail> loadGroup(String groupId);
  Future<void> addExpense(NewExpense expense);

  /// An expense's split, for the Edit split screen.
  Future<ExpenseSplit> loadExpenseSplit(String groupId, String expenseId);

  /// Changes who an expense is split between and how. Everything else about
  /// it (amount, who paid, the booking) stays as it is.
  Future<void> updateExpenseSplit(
    String groupId,
    String expenseId, {
    required SplitMethod method,
    required Map<String, int> owed,
    Map<String, int> inputs = const {},
  });

  /// Deletes an expense I added. It stays in Activity, crossed out, and no
  /// longer counts towards any balance or total.
  /// [note] is an optional reason, shown with it in Activity.
  Future<void> deleteExpense(String groupId, String expenseId, {String? note});

  /// Records that money changed hands. [method] says how (cash, a pay
  /// link, a bank transfer); null when not known.
  Future<void> recordPayment({
    required String groupId,
    required String fromMemberId,
    required String toMemberId,
    required Money amount,
    PaymentMethod? method,
  });

  /// Records a settle-up: one payment per group (several when settling
  /// across groups), saved together, and tells everyone it touches how the
  /// amount was worked out, by phone notification and email.
  ///
  /// Here: just the payments. The live server also sends the notice.
  Future<void> recordSettlement({
    required List<SettlementPayment> payments,
    required SettleNotice notice,
    PaymentMethod? method,
  }) async {
    for (final p in payments) {
      await recordPayment(
        groupId: p.groupId,
        fromMemberId: p.fromMemberId,
        toMemberId: p.toMemberId,
        amount: p.amount,
        method: method,
      );
    }
  }

  /// How [userId] likes to get paid (only people I share a group with).
  /// Empty for placeholders and for people who have not added any.
  Future<List<PayoutMethod>> loadPayoutMethods(String userId);

  /// My own ways to get paid, shown under Profile > Get paid.
  Future<List<PayoutMethod>> loadMyPayoutMethods();

  /// Adds or replaces my method of this kind.
  Future<void> savePayoutMethod(PayoutMethod method);
  Future<void> removePayoutMethod(PayoutKind kind);

  /// Creates a group with me as its first member. Returns the new id.
  Future<String> createGroup({
    required String name,
    required GroupKind kind,

    /// For Sport groups. Overrides [kind] (Padel is its own kind).
    Sport? sport,
    required String currency,
    Uint8List? photo,
    DateTime? startDate,
    DateTime? endDate,
  });

  /// Sets or clears the group's dates (both null clears them).
  Future<void> setGroupDates(String groupId, DateTime? start, DateTime? end);

  /// Sets the group's notes (empty clears them).
  Future<void> setGroupNotes(String groupId, String notes);

  /// The group's shareable join link. [renew] retires the current link so it
  /// stops working and returns a new one.
  Future<Uri> inviteLink(String groupId, {bool renew = false});

  /// My private address for forwarding booking emails to [groupId], with
  /// what arrived lately. [renew] retires the old address and makes a new one.
  Future<BookingInbox> bookingInbox(String groupId, {bool renew = false});

  /// What the invite link with [token] leads to; null if it is unknown,
  /// revoked or expired.
  Future<InvitePreview?> previewInvite(String token);

  /// The friends added by name who haven't joined yet, that someone opening
  /// this invite could be ("Which one is you?"). For a link made for one
  /// person, just them.
  Future<List<Member>> invitePlaceholders(String token);

  /// Joins the group behind the invite. Returns the group's id.
  /// [claimMemberId] takes over that added-by-name person's spot, with
  /// their expenses and balance; null joins as someone new.
  Future<String> acceptInvite(String token, {String? claimMemberId});

  /// A link just for one person added by name: whoever opens it takes over
  /// their spot without being asked which one they are.
  Future<Uri> memberInviteLink(String memberId);

  /// People added by name in this group who have been sent their own
  /// invite link (by member id), so the app can say "Invite sent".
  Future<Set<String>> invitedMemberIds(String groupId) async => const {};

  /// Adds a friend by name (a placeholder until they join with an invite).
  /// Returns their member id.
  Future<String> addMember(String groupId, String name);

  /// Makes two people in a group settle up as one ("Settle together").
  /// Expenses and splits stay as they are.
  Future<void> linkCouple(String groupId, String memberA, String memberB);

  /// Undoes [linkCouple] for the couple [memberId] is in.
  Future<void> unlinkCouple(String groupId, String memberId);

  /// Replaces the group's cover photo (JPEG bytes).
  Future<void> setGroupPhoto(String groupId, Uint8List photo);

  Future<UserSettings> loadSettings();

  /// Name and photo shown on the Profile tab.
  Future<MyProfile> loadProfile();
  Future<void> updateMyName(String name);
  Future<void> setMyPhoto(Uint8List photo);

  /// Phone, time zone and language on the Account page. Null leaves a field
  /// as it is; pass [clearPhone] / [clearTimeZone] to remove one.
  Future<void> updateAccount({
    String? phone,
    bool clearPhone = false,
    String? timeZone,
    bool clearTimeZone = false,
    String? language,
  });

  /// Starts an email change. The new address gets a confirmation link and
  /// the change only applies once it is opened.
  Future<void> changeEmail(String email);

  /// Hides a settled group from my Groups list (or shows it again).
  Future<void> setGroupArchived(String groupId, bool archived);

  /// Archives several groups at once, with one reload instead of many.
  Future<void> archiveGroups(Iterable<String> groupIds);

  /// Takes me out of a group someone else made. It disappears from my
  /// account; everyone else keeps it, and my past expenses stay in it
  /// under my name so its balances still add up.
  Future<void> leaveGroup(String groupId);

  /// Brings several archived groups back, with one reload.
  Future<void> unarchiveGroups(Iterable<String> groupIds);

  /// Deletes a group for good, with all its expenses, payments and photos,
  /// for everyone in it. Only the group's owner can; throws otherwise.
  Future<void> deleteGroup(String groupId);

  /// Settled groups (something was spent and everyone is square), newest
  /// first. [includeArchived] also lists the ones already archived.
  Future<List<GroupDetail>> settledGroups({
    bool includeArchived = true,
  }) async => [
    for (final g in await loadAllGroups())
      if (g.isSettled && (includeArchived || !g.summary.archived)) g,
  ];

  /// Profile → Settled groups. Archives every settled group, or with
  /// [delete], deletes them for good.
  ///
  /// A group is only deleted when nobody else on squareUp365 is in it (friends
  /// added by name don't count) and I made it. Groups shared with other
  /// people are archived instead, so their history stays theirs.
  Future<SettledCleanup> clearSettledGroups({required bool delete}) async {
    final settled = await settledGroups(includeArchived: delete);
    final toArchive = <String>[];
    var deleted = 0;
    for (final g in settled) {
      if (delete && g.onlyMe && g.summary.createdByMe) {
        try {
          await deleteGroup(g.summary.id);
          deleted++;
          continue;
        } catch (_) {
          // Not the owner: fall back to archiving it.
        }
      }
      if (!g.summary.archived) toArchive.add(g.summary.id);
    }
    if (toArchive.isNotEmpty) {
      await archiveGroups(toArchive);
    } else if (deleted > 0) {
      notifyListeners();
    }
    return SettledCleanup(archived: toArchive.length, deleted: deleted);
  }

  /// People I blocked, newest first.
  Future<List<BlockedPerson>> loadBlocked();
  Future<void> block(Member member);
  Future<void> unblock(String userId);

  /// Sends a report to squareUp365 support. The person reported isn't told.
  Future<void> report(
    ReportTarget target,
    ReportReason reason, {
    String details = '',
  });

  /// Deletes the account. Groups keep the person's history under their name.
  Future<void> deleteAccount();

  /// [auto] is true when the app picked it from the device's country.
  Future<void> setSettleCurrency(String currency, {bool auto = false});

  /// Latest daily rates (null if none are available yet).
  Future<ExchangeRates?> loadRates();

  /// Settings plus rates, ready for the screens.
  Future<SettleView> loadSettleView();

  /// Every group I'm in, with its expenses. Newest group first.
  Future<List<GroupDetail>> loadAllGroups() async =>
      Future.wait([for (final g in await loadGroups()) loadGroup(g.id)]);

  /// What other members did in my groups, newest first (at most 100).
  /// Ones since I last cleared the bell are marked unread.
  Future<List<AppNotification>> loadNotifications();

  /// How many notifications are unread, for the badge on the bell.
  Future<int> unreadCount() async =>
      (await loadNotifications()).where((n) => n.unread).length;

  /// Clears the bell: everything up to now counts as read.
  Future<void> markAllRead();

  /// Takes one notification off my list (the X). Others still see it.
  Future<void> dismissNotification(String id);

  /// Takes every notification so far off my list (Clear all), and clears
  /// the badge. New ones still arrive.
  Future<void> clearNotifications();

  /// Which pushes I want.
  Future<NotifySettings> loadNotifySettings();
  Future<void> setNotifySettings({bool? expenses, bool? payments, bool? email});

  /// Remembers this phone so the server can send it pushes.
  /// [platform] is 'ios' or 'android'.
  Future<void> registerPushDevice(String token, String platform);

  /// Expenses and payments across all my groups, newest first.
  Future<List<ActivityEntry>> loadActivity() =>
      remember('activity', () async => _activityOf(await loadAllGroups()));

  static List<ActivityEntry> _activityOf(List<GroupDetail> groups) {
    final out = <ActivityEntry>[];
    for (final g in groups) {
      // Archived settled groups are hidden from every screen.
      if (g.summary.hidden) continue;
      String name(Member m) => m.isMe ? 'You' : m.name;
      for (final e in [...g.expenses, ...g.deletedExpenses]) {
        final c = categoryById(e.categoryId);
        out.add(
          ActivityEntry(
            groupId: g.summary.id,
            groupName: g.summary.name,
            title: e.description,
            subtitle: '${e.iPaid ? 'You' : e.paidBy} paid ${e.amount.format()}',
            date: e.date,
            icon: expenseIcon(c.id, e.description, sport: g.summary.sport),
            color: e.colorOr(c.color),
            amount: e.amount,
            effect: e.myShare.isZero ? null : e.myShare,
            search: '${c.name} ${e.notes ?? ''} ${e.venue?.name ?? ''}',
            deletedAt: e.deletedAt,
            deletedBy: e.deletedBy,
            deletedNote: e.deletedNote,
          ),
        );
      }
      for (final p in g.payments) {
        out.add(
          ActivityEntry(
            groupId: g.summary.id,
            groupName: g.summary.name,
            title: '${name(p.from)} paid ${name(p.to)}',
            subtitle: 'Settle-up payment',
            date: p.date,
            icon: Icons.handshake_rounded,
            color: const Color(0xFF3F987C),
            amount: p.amount,
            effect: p.from.isMe
                ? p.amount
                : (p.to.isMe
                      ? Money(-p.amount.minor, p.amount.currency)
                      : null),
          ),
        );
      }
    }
    out.sort((a, b) => b.date.compareTo(a.date));
    return out;
  }
}

/// What [SquaredRepository.clearSettledGroups] did.
class SettledCleanup {
  const SettledCleanup({required this.archived, required this.deleted});
  final int archived;
  final int deleted;
}

class _Kept {
  _Kept(this.future, {this.last, this.lastAt});

  /// An answer from an earlier run of the app: only for showing.
  _Kept.saved(Object this.last, DateTime this.lastAt)
    : future = Future.value(last) {
    expired = true;
  }

  final Future<Object?> future;

  /// The answer before this one, shown until [value] arrives.
  Object? last;
  final DateTime? lastAt;
  bool expired = false;

  /// When the answer to show was asked for.
  DateTime? get arrivedAt => value != null ? _at : lastAt;
  final _at = DateTime.now();
  Object? value;
  bool get fresh =>
      !expired && DateTime.now().difference(_at) < SquaredRepository.keepFor;
}

/// A suggested payment that involves me, with the group it belongs to.
class PendingPayment {
  PendingPayment(
    this.group,
    this.from,
    this.to,
    this.amount, {
    List<LedgerPart>? ledger,
  }) : ledger = ledger ?? [(from: from.id, to: to.id, amount: amount)];
  final GroupDetail group;

  /// A person, or a couple who settle together ([Member.isCouple]). When I'm
  /// in the couple, [Member.isMe] is true, so it counts as mine.
  final Member from;
  final Member to;

  /// In my settle currency, as shown.
  final Money amount;

  /// What recording it in the group saves (in the group's own currency
  /// when it is kept in one; one row per currency when needed).
  final List<LedgerPart> ledger;

  /// Every suggested payment in [g], mine or not.
  static List<PendingPayment> inGroup(GroupDetail g, SettleView view) => [
    for (final p in view.payments(g))
      PendingPayment(
        g,
        g.settleMember(p.transfer.from),
        g.settleMember(p.transfer.to),
        p.shown,
        ledger: p.parts,
      ),
  ];

  /// Every suggested payment I'm part of, across all groups.
  static List<PendingPayment> mine(List<GroupDetail> groups, SettleView view) =>
      [
        for (final g in groups)
          for (final p in inGroup(g, view))
            if (p.from.isMe || p.to.isMe) p,
      ];
}

/// One payment in a settle-up, in the group's own currency.
typedef SettlementPayment = ({
  String groupId,
  String fromMemberId,
  String toMemberId,
  Money amount,
});

/// What I owe or am owed by one person, netted across groups ("settle
/// across groups"). Each [legs] entry is still recorded in its own group, so
/// every group's ledger squares up, while only the [amount] difference
/// actually changes hands.
class CombinedPayment {
  CombinedPayment(this.from, this.to, this.amount, this.legs);

  /// Who pays the net amount. When [amount] is zero the two are even and
  /// [from] is the other person.
  final Member from;
  final Member to;
  final Money amount;

  /// One suggested payment per group, in either direction.
  final List<PendingPayment> legs;

  /// The person on the other side (not me).
  Member get other => from.isMe ? to : from;

  /// My side: me, or me and my partner.
  Member get us => from.isMe ? from : to;

  /// Tells this payment's row from the others: the other side, plus my side
  /// when I settle with a partner.
  String get keyName => us.isCouple
      ? '${us.accountKey}|${other.accountKey}'
      : '${other.accountKey}';

  bool get isEven => amount.minor == 0;

  /// My [payments] with each person who is in two or more of them, netted
  /// into one. People not on the app yet (placeholders) can't be matched
  /// across groups, so they keep separate payments, as do mixed currencies.
  /// A couple is only matched with the same couple, on either side: what Sam
  /// owes alone in another group stays apart from what Sam & Alex owe.
  /// Returns the combined payments and the payments left as they were, both
  /// in the original order.
  static (List<CombinedPayment>, List<PendingPayment>) combine(
    List<PendingPayment> payments,
  ) {
    final byUser = <String, List<PendingPayment>>{};
    for (final p in payments) {
      final other = p.from.isMe ? p.to : p.from;
      final mine = p.from.isMe ? p.from : p.to;
      if (!mine.isMe || other.accountKey == null) continue;
      final us = mine.isCouple ? mine.accountKey : 'me';
      if (us == null) continue;
      (byUser['$us|${other.accountKey}'] ??= []).add(p);
    }
    final combined = <CombinedPayment>[];
    final used = <PendingPayment>{};
    for (final legs in byUser.values) {
      final groups = {for (final l in legs) l.group.summary.id};
      final currencies = {for (final l in legs) l.amount.currency};
      if (groups.length < 2 || currencies.length != 1) continue;
      var net = 0; // What they owe me, in minor units.
      for (final l in legs) {
        net += l.to.isMe ? l.amount.minor : -l.amount.minor;
      }
      final first = legs.first;
      final me = first.from.isMe ? first.from : first.to;
      final them = first.from.isMe ? first.to : first.from;
      final amount = Money(net.abs(), currencies.single);
      combined.add(
        net < 0
            ? CombinedPayment(me, them, amount, legs)
            : CombinedPayment(them, me, amount, legs),
      );
      used.addAll(legs);
    }
    return (
      combined,
      [
        for (final p in payments)
          if (!used.contains(p)) p,
      ],
    );
  }
}

/// Totals across all groups for the Home header.
class OverallBalance {
  OverallBalance(this.owedToMe, this.iOwe);
  final Money owedToMe;
  final Money iOwe;
  Money get net => owedToMe - iOwe;

  /// One entry in the settle currency, plus extra entries only for groups
  /// whose currencies could not be converted.
  static List<OverallBalance> from(List<GroupSummary> groups, SettleView view) {
    final owed = <String, int>{};
    final owe = <String, int>{};
    void add(Money m) {
      if (m.isPositive) owed[m.currency] = (owed[m.currency] ?? 0) + m.minor;
      if (m.isNegative) owe[m.currency] = (owe[m.currency] ?? 0) - m.minor;
    }

    for (final g in groups) {
      final total = view.myTotal(g);
      if (total != null) {
        add(total);
      } else {
        g.myBalances.forEach(add);
      }
    }
    final currencies = {...owed.keys, ...owe.keys}.toList()
      ..sort(
        (a, b) =>
            a == view.currency ? -1 : (b == view.currency ? 1 : a.compareTo(b)),
      );
    return [
      for (final c in currencies)
        OverallBalance(Money(owed[c] ?? 0, c), Money(owe[c] ?? 0, c)),
    ];
  }

  /// Home's two cards: the sum of the payments I'm part of, so each card
  /// adds up to the rows its breakdown window lists. With "Simplify
  /// payments" off I can owe one person and be owed by others in the same
  /// group; a group's net balance would hide that, these totals don't.
  /// Same shape as [from]: settle currency first, then any currency that
  /// could not be converted.
  static List<OverallBalance> fromPayments(
    List<PendingPayment> payments,
    String settleCurrency,
  ) {
    final owed = <String, int>{};
    final owe = <String, int>{};
    for (final p in payments) {
      final m = p.amount;
      if (p.to.isMe) owed[m.currency] = (owed[m.currency] ?? 0) + m.minor;
      if (p.from.isMe) owe[m.currency] = (owe[m.currency] ?? 0) + m.minor;
    }
    final currencies = {...owed.keys, ...owe.keys}.toList()
      ..sort(
        (a, b) => a == settleCurrency
            ? -1
            : (b == settleCurrency ? 1 : a.compareTo(b)),
      );
    return [
      for (final c in currencies)
        OverallBalance(Money(owed[c] ?? 0, c), Money(owe[c] ?? 0, c)),
    ];
  }
}

/// Home and Groups order: pinned groups first, in the order they were put
/// in, then every other group by its latest expense or payment.
List<GroupDetail> orderGroups(List<GroupDetail> groups, List<String> pinned) {
  final rank = {for (final (i, id) in pinned.indexed) id: i};
  return [...groups]..sort((a, b) {
    final ra = rank[a.summary.id];
    final rb = rank[b.summary.id];
    if (ra != null || rb != null) {
      if (ra == null) return 1;
      if (rb == null) return -1;
      return ra.compareTo(rb);
    }
    final byActivity = b.summary.lastActivity.compareTo(a.summary.lastActivity);
    return byActivity != 0
        ? byActivity
        : b.summary.createdAt.compareTo(a.summary.createdAt);
  });
}

/// The groups Home lists: the top four, plus any further down that are pinned
/// or where money is still owed. The rest are under "See all".
List<GroupDetail> homeGroups(List<GroupDetail> groups, List<String> pinned) => [
  for (final (i, g) in orderGroups(groups, pinned).indexed)
    if (i < 4 || pinned.contains(g.summary.id) || !g.summary.allSquare) g,
];

/// The pinned list after a drag in a list ordered by [orderGroups].
///
/// [shown] is the ids on screen in order, [from] where the dragged group
/// was and [to] where it ended up, counted with it taken out.
///
/// Only pinned groups keep a hand-made order, so:
/// * dropped among the pinned groups (or just below the last one), the
///   group is pinned at that spot;
/// * a pinned group dragged further down, among the others, is unpinned;
/// * an unpinned group moved among the others changes nothing, as those
///   follow the latest activity. Returns null then.
List<String>? pinnedAfterMove(
  List<String> pinned,
  List<String> shown, {
  required int from,
  required int to,
}) {
  final moved = shown[from];
  final rest = [...shown]..removeAt(from);
  final at = to;
  final pinnedShown = [
    for (final id in rest)
      if (pinned.contains(id)) id,
  ];
  final out = [...pinned]..remove(moved);
  if (at > pinnedShown.length) {
    return pinned.contains(moved) ? out : null;
  }
  if (at < pinnedShown.length) {
    out.insert(out.indexOf(pinnedShown[at]), moved);
  } else if (pinnedShown.isEmpty) {
    out.insert(0, moved);
  } else {
    out.insert(out.indexOf(pinnedShown.last) + 1, moved);
  }
  return out;
}
