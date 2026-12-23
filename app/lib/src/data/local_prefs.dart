import 'dart:convert';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:material_ui/material_ui.dart' show ThemeMode;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:squared_core/squared_core.dart';

import 'booking.dart';

/// Settings kept on this phone only.
class LocalPrefs {
  LocalPrefs._();

  static Future<SharedPreferences?> _prefs() async {
    try {
      return await SharedPreferences.getInstance();
    } catch (_) {
      return null; // No plugin (tests): behave as if nothing is saved.
    }
  }

  static const _lockKey = 'app_lock';

  /// Ask for Face ID / Touch ID / passcode when opening the app.
  static Future<bool> appLock() async =>
      (await _prefs())?.getBool(_lockKey) ?? false;

  static Future<void> setAppLock(bool on) async =>
      (await _prefs())?.setBool(_lockKey, on);

  static const _themeKey = 'theme_mode';

  /// Light, dark or system. System when nothing is saved.
  static Future<ThemeMode> themeMode() async {
    final name = (await _prefs())?.getString(_themeKey);
    return ThemeMode.values.asNameMap()[name] ?? ThemeMode.system;
  }

  static Future<void> setThemeMode(ThemeMode mode) async =>
      (await _prefs())?.setString(_themeKey, mode.name);

  static String _splitKey(String groupId) => 'default_split_$groupId';

  static Future<DefaultSplit?> defaultSplit(String groupId) async {
    final raw = (await _prefs())?.getString(_splitKey(groupId));
    if (raw == null) return null;
    try {
      return DefaultSplit.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      return null;
    }
  }

  static Future<void> setDefaultSplit(String groupId, DefaultSplit? s) async {
    final p = await _prefs();
    if (s == null) {
      await p?.remove(_splitKey(groupId));
    } else {
      await p?.setString(_splitKey(groupId), jsonEncode(s.toJson()));
    }
  }

  static const _venueKey = 'last_booking_venue';

  /// The court picked for the last booking, so the next one starts with it.
  static Future<Venue?> lastVenue() async {
    final raw = (await _prefs())?.getString(_venueKey);
    if (raw == null) return null;
    try {
      return Venue.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      return null;
    }
  }

  static Future<void> setLastVenue(Venue v) async =>
      (await _prefs())?.setString(_venueKey, jsonEncode(v.toJson()));

  /// Settle up always shows the fewest payments. Tests can turn this off to
  /// check the person-to-person debts straight from the bills.
  @visibleForTesting
  static bool simplifyForTests = true;

  static Future<bool> simplifyDebts() async => simplifyForTests;

  @visibleForTesting
  static Future<void> setSimplifyDebts(bool on) async => simplifyForTests = on;

  static const _acrossKey = 'settle_across_groups';

  /// Settle up nets what I and each person owe across groups into one
  /// payment. Off until turned on.
  static Future<bool> settleAcrossGroups() async =>
      (await _prefs())?.getBool(_acrossKey) ?? false;

  static Future<void> setSettleAcrossGroups(bool on) async =>
      (await _prefs())?.setBool(_acrossKey, on);

  static const _mathsKey = 'settle_show_calculations';

  /// Settle up shows how simplifying worked out each group's payments.
  static Future<bool> settleShowCalculations() async =>
      (await _prefs())?.getBool(_mathsKey) ?? false;

  static Future<void> setSettleShowCalculations(bool on) async =>
      (await _prefs())?.setBool(_mathsKey, on);

  static const _calendarKey = 'calendar_added_expenses';

  /// Bookings (expense ids) already added to this phone's calendar.
  static Future<List<String>> calendarAdded() async =>
      (await _prefs())?.getStringList(_calendarKey) ?? const [];

  static Future<void> setCalendarAdded(List<String> ids) async =>
      (await _prefs())?.setStringList(_calendarKey, ids);

  static const _pinnedKey = 'pinned_groups';

  static String _pinnedFor(String? account) =>
      account == null ? _pinnedKey : '$_pinnedKey:$account';

  /// Groups pinned to the top of Home and Groups, in the order shown. With
  /// an [account], this is this device's copy of that account's pins.
  static Future<List<String>> pinnedGroups([String? account]) async {
    final prefs = await _prefs();
    final ids = prefs?.getStringList(_pinnedFor(account));
    if (ids != null || account == null) return ids ?? const [];
    // Pins from before they were kept per account go to whoever signs in.
    final old = prefs?.getStringList(_pinnedKey);
    if (old == null) return const [];
    await prefs!.setStringList(_pinnedFor(account), old);
    await prefs.remove(_pinnedKey);
    return old;
  }

  static Future<void> setPinnedGroups(
    List<String> ids, [
    String? account,
  ]) async => (await _prefs())?.setStringList(_pinnedFor(account), ids);

  /// This device's pins have been combined with the account's once. From
  /// then on the account's list is the right one.
  static Future<bool> pinsJoined(String account) async =>
      (await _prefs())?.getBool('pins_joined:$account') ?? false;

  static Future<void> setPinsJoined(String account) async =>
      (await _prefs())?.setBool('pins_joined:$account', true);

  /// Pins changed here that the account doesn't have yet (no signal).
  static Future<bool> pinsUnsaved(String account) async =>
      (await _prefs())?.getBool('pins_unsaved:$account') ?? false;

  static Future<void> setPinsUnsaved(String account, bool unsaved) async =>
      (await _prefs())?.setBool('pins_unsaved:$account', unsaved);

  static const _pinUsedKey = 'pin_used';

  /// I've pinned a group at least once, so the "Swipe right to pin" tip
  /// is no longer shown, even after unpinning everything.
  static Future<bool> pinUsed() async =>
      (await _prefs())?.getBool(_pinUsedKey) ?? false;

  static Future<void> setPinUsed() async =>
      (await _prefs())?.setBool(_pinUsedKey, true);

  static const _requestKey = 'request_payout_kind';

  /// The way to get paid picked last time on Settle up (e.g. "monzo"), so
  /// the next request starts with it.
  static Future<String?> lastRequestKind() async =>
      (await _prefs())?.getString(_requestKey);

  static Future<void> setLastRequestKind(String kind) async =>
      (await _prefs())?.setString(_requestKey, kind);
}

/// How a group usually splits: who takes part and, for percentages, each
/// person's share.
class DefaultSplit {
  const DefaultSplit({
    required this.method,
    required this.participants,
    this.inputs = const {},
    this.members,
  });

  final SplitMethod method;
  final List<String> participants;
  final Map<String, String> inputs;

  /// Everyone in the group when the split was saved, so people who join
  /// later can be told apart from people left out on purpose. Null for
  /// splits saved before this was kept.
  final List<String>? members;

  /// Of [groupMembers], the ones who joined after this split was saved.
  List<String> newcomers(List<String> groupMembers) => members == null
      ? const []
      : [
          for (final m in groupMembers)
            if (!members!.contains(m)) m,
        ];

  Map<String, dynamic> toJson() => {
    'method': method.name,
    'participants': participants,
    'inputs': inputs,
    if (members != null) 'members': members,
  };

  factory DefaultSplit.fromJson(Map<String, dynamic> j) => DefaultSplit(
    method: SplitMethod.values.byName(j['method'] as String),
    participants: [for (final p in j['participants'] as List) p as String],
    inputs: {
      for (final e in (j['inputs'] as Map? ?? {}).entries)
        e.key as String: e.value as String,
    },
    members: switch (j['members']) {
      final List m => [for (final x in m) x as String],
      _ => null,
    },
  );
}
