import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:squared_core/squared_core.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../config.dart';

import 'booking.dart';
import 'models.dart';
import 'repository.dart';
import 'settle_view.dart';

/// Reads and writes the Supabase schema in /supabase/migrations.
///
/// Row-level security on the server decides what each user can see, so these
/// queries never need to filter by "my groups" for safety, only for speed.
class SupabaseRepository extends SquaredRepository {
  SupabaseRepository(this._db);

  final SupabaseClient _db;

  String get _uid => _db.auth.currentUser!.id;

  /// Signed links for private storage files, by path. Missing ones are left
  /// out so a broken file never breaks a screen.
  Future<Map<String, ImageProvider>> _images(
    String bucket,
    Iterable<String?> paths,
  ) async {
    final wanted = paths.whereType<String>().toSet().toList();
    if (wanted.isEmpty) return {};
    try {
      final urls = await _db.storage
          .from(bucket)
          .createSignedUrlsResult(wanted, 60 * 60 * 24);
      return {
        for (final u in urls.whereType<SignedUrlSuccess>())
          u.path: NetworkImage(u.signedUrl),
      };
    } catch (_) {
      return {};
    }
  }

  Future<String> _upload(String bucket, String path, Uint8List bytes) async {
    await _db.storage
        .from(bucket)
        .uploadBinary(
          path,
          bytes,
          fileOptions: const FileOptions(contentType: 'image/jpeg'),
        );
    return path;
  }

  @override
  Future<String> createGroup({
    required String name,
    required GroupKind kind,
    required String currency,
    Uint8List? photo,
    DateTime? startDate,
    DateTime? endDate,
  }) async {
    final row = await _db
        .from('groups')
        .insert({
          'name': name,
          'kind': kind.name,
          'default_currency': currency,
          'created_by': _uid,
          'start_date': ?_day(startDate),
          if (startDate != null) 'end_date': ?_day(endDate),
        })
        .select('id')
        .single();
    final id = row['id'] as String;
    if (photo != null) await setGroupPhoto(id, photo);
    notifyListeners();
    return id;
  }

  @override
  Future<void> addMember(String groupId, String name) async {
    await _db.from('group_members').insert({
      'group_id': groupId,
      'display_name': name,
    });
    notifyListeners();
  }

  @override
  Future<void> setGroupPhoto(String groupId, Uint8List photo) async {
    final path = await _upload(
      'group-images',
      '$groupId/cover-${DateTime.now().millisecondsSinceEpoch}.jpg',
      photo,
    );
    await _db.from('groups').update({'image_path': path}).eq('id', groupId);
    notifyListeners();
  }

  @override
  Future<MyProfile> loadProfile() async {
    final p = await _db
        .from('profiles')
        .select('display_name, avatar_path, phone, time_zone, language')
        .eq('id', _uid)
        .single();
    final path = p['avatar_path'] as String?;
    final photos = await _images('avatars', [path]);
    return MyProfile(
      name: p['display_name'] as String,
      email: _db.auth.currentUser?.email,
      photo: photos[path],
      phone: p['phone'] as String?,
      timeZone: p['time_zone'] as String?,
      language: p['language'] as String? ?? 'en',
    );
  }

  @override
  Future<void> updateAccount({
    String? phone,
    bool clearPhone = false,
    String? timeZone,
    bool clearTimeZone = false,
    String? language,
  }) async {
    final changes = <String, Object?>{
      if (clearPhone) 'phone': null,
      'phone': ?phone,
      if (clearTimeZone) 'time_zone': null,
      'time_zone': ?timeZone,
      'language': ?language,
    };
    if (changes.isEmpty) return;
    await _db.from('profiles').update(changes).eq('id', _uid);
    notifyListeners();
  }

  @override
  Future<void> changeEmail(String email) async {
    await _db.auth.updateUser(
      UserAttributes(email: email),
      emailRedirectTo: AppConfig.authRedirectUrl,
    );
  }

  static String? _day(DateTime? d) => d == null
      ? null
      : '${d.year.toString().padLeft(4, '0')}-'
            '${d.month.toString().padLeft(2, '0')}-'
            '${d.day.toString().padLeft(2, '0')}';

  @override
  Future<void> setGroupDates(
    String groupId,
    DateTime? start,
    DateTime? end,
  ) async {
    await _db
        .from('groups')
        .update({
          'start_date': _day(start),
          'end_date': start == null ? null : _day(end),
        })
        .eq('id', groupId);
    notifyListeners();
  }

  @override
  Future<void> setGroupNotes(String groupId, String notes) async {
    final clean = notes.trim();
    await _db
        .from('groups')
        .update({'description': clean.isEmpty ? null : clean})
        .eq('id', groupId);
    notifyListeners();
  }

  @override
  Future<Uri> inviteLink(String groupId, {bool renew = false}) async {
    final token = await _db.rpc(
      'group_invite_link',
      params: {'p_group': groupId, 'p_new': renew},
    );
    return joinUri(token as String);
  }

  @override
  Future<void> setGroupArchived(String groupId, bool archived) async {
    if (archived) {
      await _db.from('group_archives').upsert({
        'user_id': _uid,
        'group_id': groupId,
      });
    } else {
      await _db
          .from('group_archives')
          .delete()
          .eq('user_id', _uid)
          .eq('group_id', groupId);
    }
    notifyListeners();
  }

  @override
  Future<List<BlockedPerson>> loadBlocked() async {
    final rows = await _db
        .from('user_blocks')
        .select('blocked_id, blocked_name, created_at')
        .eq('blocker_id', _uid)
        .order('created_at', ascending: false);
    return [
      for (final r in rows)
        BlockedPerson(
          userId: r['blocked_id'] as String,
          name: r['blocked_name'] as String,
          since: DateTime.parse(r['created_at'] as String),
        ),
    ];
  }

  @override
  Future<void> block(Member member) async {
    final id = member.userId;
    if (id == null || id == _uid) return;
    await _db.from('user_blocks').upsert({
      'blocker_id': _uid,
      'blocked_id': id,
      'blocked_name': member.name,
    });
    notifyListeners();
  }

  @override
  Future<void> unblock(String userId) async {
    await _db
        .from('user_blocks')
        .delete()
        .eq('blocker_id', _uid)
        .eq('blocked_id', userId);
    notifyListeners();
  }

  @override
  Future<void> updateMyName(String name) async {
    await _db.from('profiles').update({'display_name': name}).eq('id', _uid);
    notifyListeners();
  }

  @override
  Future<void> setMyPhoto(Uint8List photo) async {
    final path = await _upload(
      'avatars',
      '$_uid/avatar-${DateTime.now().millisecondsSinceEpoch}.jpg',
      photo,
    );
    await _db.from('profiles').update({'avatar_path': path}).eq('id', _uid);
    notifyListeners();
  }

  @override
  Future<void> deleteAccount() async {
    try {
      final files = await _db.storage.from('avatars').list(path: _uid);
      if (files.isNotEmpty) {
        await _db.storage.from('avatars').remove([
          for (final f in files) '$_uid/${f.name}',
        ]);
      }
    } catch (_) {
      // A leftover photo must not block deleting the account.
    }
    await _db.rpc('delete_my_account');
    await _db.auth.signOut();
  }

  @override
  Future<List<GroupSummary>> loadGroups() async {
    final mine = await _db
        .from('group_members')
        .select(
          'id, group_id, groups(id, name, kind, image_path, created_at, '
          'start_date, end_date, description)',
        )
        .eq('user_id', _uid)
        .isFilter('left_at', null);
    if (mine.isEmpty) return [];

    final groupIds = [for (final r in mine) r['group_id'] as String];
    final balanceRows = await _db
        .from('member_balances')
        .select('group_id, member_id, currency, balance_minor')
        .inFilter('group_id', groupIds);
    final members = await _db
        .from('group_members')
        .select('group_id')
        .inFilter('group_id', groupIds)
        .isFilter('left_at', null);
    final images = await _images('group-images', [
      for (final r in mine) (r['groups'] as Map)['image_path'] as String?,
    ]);
    final archived = {
      for (final r
          in await _db
              .from('group_archives')
              .select('group_id')
              .eq('user_id', _uid))
        r['group_id'] as String,
    };

    final groups = [
      for (final r in mine)
        GroupSummary(
          id: r['group_id'] as String,
          name: (r['groups'] as Map)['name'] as String,
          kind: GroupKind.parse((r['groups'] as Map)['kind'] as String?),
          image: images[(r['groups'] as Map)['image_path']],
          createdAt: DateTime.parse(
            (r['groups'] as Map)['created_at'] as String,
          ),
          memberCount: members
              .where((m) => m['group_id'] == r['group_id'])
              .length,
          myMemberId: r['id'] as String,
          archived: archived.contains(r['group_id']),
          startDate: _date((r['groups'] as Map)['start_date']),
          endDate: _date((r['groups'] as Map)['end_date']),
          notes: (r['groups'] as Map)['description'] as String?,
          balances: _balanceMap(
            balanceRows.where((b) => b['group_id'] == r['group_id']),
          ),
        ),
    ]..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return groups;
  }

  static DateTime? _timestamp(Object? v) =>
      v == null ? null : DateTime.parse(v as String).toLocal();

  static DateTime? _date(Object? v) =>
      v is String ? DateTime.tryParse(v) : null;

  static Map<String, Map<String, int>> _balanceMap(Iterable<Map> rows) {
    final out = <String, Map<String, int>>{};
    for (final b in rows) {
      (out[b['currency'] as String] ??= {})[b['member_id'] as String] =
          (b['balance_minor'] as num).toInt();
    }
    return out;
  }

  @override
  Future<UserSettings> loadSettings() async {
    final p = await _db
        .from('profiles')
        .select('settle_currency, settle_currency_auto')
        .eq('id', _uid)
        .single();
    return UserSettings(
      settleCurrency: p['settle_currency'] as String,
      auto: p['settle_currency_auto'] as bool,
    );
  }

  @override
  Future<void> setSettleCurrency(String currency, {bool auto = false}) async {
    await _db
        .from('profiles')
        .update({'settle_currency': currency, 'settle_currency_auto': auto})
        .eq('id', _uid);
    notifyListeners();
  }

  @override
  Future<ExchangeRates?> loadRates() async {
    final rows = await _db
        .from('exchange_rates')
        .select('currency, per_usd, rate_date');
    if (rows.length < 2) return null;
    return ExchangeRates(
      base: 'USD',
      perBase: {
        for (final r in rows)
          r['currency'] as String: num.parse(r['per_usd'].toString()),
      },
      asOf: rows
          .map((r) => DateTime.parse(r['rate_date'] as String))
          .reduce((a, b) => a.isAfter(b) ? a : b),
    );
  }

  @override
  Future<SettleView> loadSettleView() async {
    final settings = await loadSettings();
    return SettleView(
      currency: settings.settleCurrency,
      rates: await loadRates(),
    );
  }

  @override
  Future<GroupDetail> loadGroup(String groupId) async {
    final group = await _db
        .from('groups')
        .select(
          'id, name, kind, image_path, default_currency, created_at, '
          'start_date, end_date, description',
        )
        .eq('id', groupId)
        .single();
    final memberRows = await _db
        .from('group_members')
        .select('id, user_id, display_name')
        .eq('group_id', groupId)
        .order('created_at');
    final members = [
      for (final m in memberRows)
        Member(
          id: m['id'] as String,
          name: m['display_name'] as String,
          userId: m['user_id'] as String?,
          isMe: m['user_id'] == _uid,
        ),
    ];
    final me = members.where((m) => m.isMe).firstOrNull;
    Member byId(String id) => members.firstWhere((m) => m.id == id);
    final archivedRow = await _db
        .from('group_archives')
        .select('group_id')
        .eq('user_id', _uid)
        .eq('group_id', groupId)
        .maybeSingle();

    final expenseRows = await _db
        .from('expenses')
        .select(
          'id, description, notes, category_id, currency, amount_minor, '
          'expense_date, created_by, deleted_at, deleted_by, deleted_note, '
          'venue_name, venue_address, venue_lat, venue_lng, '
          'booking_date, booking_start, booking_end, '
          'receipts(storage_path), '
          'expense_payers(member_id, amount_minor), '
          'expense_splits(member_id, owed_minor)',
        )
        .eq('group_id', groupId)
        .order('expense_date', ascending: false)
        .order('created_at', ascending: false)
        .limit(200);

    final paymentRows = await _db
        .from('payments')
        .select(
          'id, from_member_id, to_member_id, currency, amount_minor, paid_on',
        )
        .eq('group_id', groupId)
        .isFilter('deleted_at', null)
        .order('paid_on', ascending: false);

    final balanceRows = await _db
        .from('member_balances')
        .select('member_id, currency, balance_minor')
        .eq('group_id', groupId);
    final balances = _balanceMap(balanceRows);
    final groupImage = await _images('group-images', [
      group['image_path'] as String?,
    ]);
    String? receiptPath(Map e) =>
        ((e['receipts'] as List?)?.firstOrNull as Map?)?['storage_path']
            as String?;
    final receipts = await _images('receipts', [
      for (final e in expenseRows) receiptPath(e),
    ]);

    int sumFor(List rows, String key, String? memberId) => rows
        .where((r) => r['member_id'] == memberId)
        .fold(0, (a, r) => a + (r[key] as num).toInt());

    String? personName(String? userId) {
      if (userId == null) return null;
      if (userId == _uid) return 'You';
      return members.where((m) => m.userId == userId).firstOrNull?.name ??
          'Someone';
    }

    ExpenseItem expenseItem(Map e) {
      final payers = e['expense_payers'] as List;
      final splits = e['expense_splits'] as List;
      final currency = e['currency'] as String;
      return ExpenseItem(
        id: e['id'] as String,
        description: e['description'] as String,
        categoryId: e['category_id'] as String,
        amount: Money((e['amount_minor'] as num).toInt(), currency),
        date: DateTime.parse(e['expense_date'] as String),
        paidBy: payers
            .map((p) => byId(p['member_id'] as String).name)
            .join(' and '),
        iPaid: payers.any((p) => p['member_id'] == me?.id),
        myShare: Money(
          sumFor(payers, 'amount_minor', me?.id) -
              sumFor(splits, 'owed_minor', me?.id),
          currency,
        ),
        peopleCount: splits.length,
        myCost: sumFor(splits, 'owed_minor', me?.id),
        notes: e['notes'] as String?,
        receipt: receipts[receiptPath(e)],
        addedByMe: e['created_by'] == _uid,
        deletedAt: _timestamp(e['deleted_at']),
        deletedBy: e['deleted_at'] == null
            ? null
            : personName(e['deleted_by'] as String?) ?? 'Someone',
        deletedNote: e['deleted_note'] as String?,
        venue: Venue.fromJson({
          'name': e['venue_name'],
          'address': e['venue_address'],
          'lat': e['venue_lat'],
          'lng': e['venue_lng'],
        }),
        booking: BookingSlot.fromColumns(
          e['booking_date'],
          e['booking_start'],
          e['booking_end'],
        ),
      );
    }

    return GroupDetail(
      summary: GroupSummary(
        id: groupId,
        name: group['name'] as String,
        kind: GroupKind.parse(group['kind'] as String?),
        image: groupImage[group['image_path']],
        memberCount: members.length,
        createdAt: DateTime.parse(group['created_at'] as String),
        balances: balances,
        myMemberId: me?.id,
        archived: archivedRow != null,
        startDate: _date(group['start_date']),
        endDate: _date(group['end_date']),
        notes: group['description'] as String?,
      ),
      members: members,
      defaultCurrency: group['default_currency'] as String,
      expenses: [
        for (final e in expenseRows)
          if (e['deleted_at'] == null) expenseItem(e),
      ],
      deletedExpenses: [
        for (final e in expenseRows)
          if (e['deleted_at'] != null) expenseItem(e),
      ],
      payments: [
        for (final p in paymentRows)
          PaymentItem(
            id: p['id'] as String,
            from: byId(p['from_member_id'] as String),
            to: byId(p['to_member_id'] as String),
            amount: Money(
              (p['amount_minor'] as num).toInt(),
              p['currency'] as String,
            ),
            date: DateTime.parse(p['paid_on'] as String),
          ),
      ],
    );
  }

  @override
  Future<void> addExpense(NewExpense e) async {
    final id = await _db.rpc(
      'save_expense',
      params: {
        'payload': {
          'group_id': e.groupId,
          'description': e.description,
          'notes': e.notes,
          'category_id': e.categoryId,
          'currency': e.currency,
          'amount_minor': e.amountMinor,
          'split_method': e.method.name,
          if (e.venue case final v?) ...{
            'venue_name': v.name,
            'venue_address': v.address,
            'venue_lat': v.lat,
            'venue_lng': v.lng,
          },
          if (e.booking case final b?) ...{
            'booking_date': b.isoDate,
            'booking_start': BookingSlot.formatTime(b.start),
            'booking_end': BookingSlot.formatTime(b.end),
          },
          'payers': [
            for (final p in e.paid.entries)
              {'member_id': p.key, 'amount_minor': p.value},
          ],
          'splits': [
            for (final s in e.owed.entries)
              {
                'member_id': s.key,
                'owed_minor': s.value,
                if (e.method == SplitMethod.percentage)
                  'percent_bp': e.inputs[s.key],
                if (e.method == SplitMethod.shares) 'shares': e.inputs[s.key],
              },
          ],
        },
      },
    );
    final receipt = e.receipt;
    if (receipt != null) {
      final path = await _upload(
        'receipts',
        '${e.groupId}/$id/receipt.jpg',
        receipt,
      );
      await _db.from('receipts').insert({
        'expense_id': id,
        'storage_path': path,
        'created_by': _uid,
      });
    }
    notifyListeners();
  }

  @override
  Future<void> deleteExpense(
    String groupId,
    String expenseId, {
    String? note,
  }) async {
    final reason = note?.trim();
    // deleted_by is filled in by the database, which also checks that I am
    // the person who added the expense.
    final rows = await _db
        .from('expenses')
        .update({
          'deleted_at': DateTime.now().toUtc().toIso8601String(),
          if (reason != null && reason.isNotEmpty) 'deleted_note': reason,
        })
        .eq('id', expenseId)
        .eq('created_by', _uid)
        .select('id');
    if (rows.isEmpty) {
      throw StateError('Only the person who added this expense can delete it.');
    }
    notifyListeners();
  }

  @override
  Future<void> recordPayment({
    required String groupId,
    required String fromMemberId,
    required String toMemberId,
    required Money amount,
  }) async {
    await _db.from('payments').insert({
      'group_id': groupId,
      'from_member_id': fromMemberId,
      'to_member_id': toMemberId,
      'currency': amount.currency,
      'amount_minor': amount.minor,
    });
    notifyListeners();
  }
}
