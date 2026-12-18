import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:squared_core/squared_core.dart';

import 'expense_icons.dart';
import 'models.dart';
import 'settle_view.dart';

/// Everything the screens need from the backend. Two implementations:
/// DemoRepository (sample data, no network) and SupabaseRepository.
///
/// Listeners are notified after any write so open screens can reload.
abstract class SquaredRepository extends ChangeNotifier {
  /// Groups I'm in, newest first.
  Future<List<GroupSummary>> loadGroups();
  Future<GroupDetail> loadGroup(String groupId);
  Future<void> addExpense(NewExpense expense);

  /// Deletes an expense I added. It stays in Activity, crossed out, and no
  /// longer counts towards any balance or total.
  /// [note] is an optional reason, shown with it in Activity.
  Future<void> deleteExpense(String groupId, String expenseId, {String? note});
  Future<void> recordPayment({
    required String groupId,
    required String fromMemberId,
    required String toMemberId,
    required Money amount,
  });

  /// Creates a group with me as its first member. Returns the new id.
  Future<String> createGroup({
    required String name,
    required GroupKind kind,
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

  /// Adds a friend by name (a placeholder until they join with an invite).
  Future<void> addMember(String groupId, String name);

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

  /// People I blocked, newest first.
  Future<List<BlockedPerson>> loadBlocked();
  Future<void> block(Member member);
  Future<void> unblock(String userId);

  /// Deletes the account. Groups keep the person's history under their name.
  Future<void> deleteAccount();

  /// [auto] is true when the app picked it from the device's country.
  Future<void> setSettleCurrency(String currency, {bool auto = false});

  /// Latest daily rates (null if none are available yet).
  Future<ExchangeRates?> loadRates();

  /// Settings plus rates, ready for the screens.
  Future<SettleView> loadSettleView();

  /// Every group I'm in, with its expenses. Newest group first.
  Future<List<GroupDetail>> loadAllGroups() async => [
    for (final g in await loadGroups()) await loadGroup(g.id),
  ];

  /// Expenses and payments across all my groups, newest first.
  Future<List<ActivityEntry>> loadActivity() async {
    final out = <ActivityEntry>[];
    for (final g in await loadAllGroups()) {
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
            icon: expenseIcon(c.id, e.description),
            color: c.color,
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

/// A suggested payment that involves me, with the group it belongs to.
class PendingPayment {
  PendingPayment(this.group, this.from, this.to, this.amount);
  final GroupDetail group;
  final Member from;
  final Member to;
  final Money amount;

  /// Every suggested payment I'm part of, across all groups.
  static List<PendingPayment> mine(List<GroupDetail> groups, SettleView view) =>
      [
        for (final g in groups)
          for (final (t, currency) in view.suggestions(g.balances))
            if (g.member(t.from).isMe || g.member(t.to).isMe)
              PendingPayment(
                g,
                g.member(t.from),
                g.member(t.to),
                Money(t.amount, currency),
              ),
      ];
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
}
