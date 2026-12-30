import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show compute;

import 'package:material_ui/material_ui.dart';

import 'local_prefs.dart';

import 'package:squared_core/squared_core.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../config.dart';

import 'booking.dart';
import 'models.dart';
import 'payout.dart';
import 'repository.dart';
import 'saved_copy.dart';
import 'settle_view.dart';

/// Reads and writes the Supabase schema in /supabase/migrations.
///
/// Row-level security on the server decides what each user can see, so these
/// queries never need to filter by "my groups" for safety, only for speed.
typedef _Rows = List<Map<String, dynamic>>;

class SupabaseRepository extends SquaredRepository {
  /// [saved] keeps a copy of my groups between runs of the app.
  SupabaseRepository(this._db, {SavedCopy? saved})
    : _copy = saved,
      _keptFor = _db.auth.currentUser?.id {
    _db.auth.onAuthStateChange.listen(
      (change) {
        final user = change.session?.user.id;
        if (user != _keptFor || user == null) {
          // Signed in, out or as someone else: nothing kept so far applies.
          _keptFor = user;
          clearKept();
          showingSavedFrom.value = null;
          _forgetSaved();
        } else if (change.event != AuthChangeEvent.tokenRefreshed &&
            change.event != AuthChangeEvent.initialSession) {
          clearKept();
        }
      },
      // No signal while renewing the sign-in: it is tried again later.
      onError: (_) {},
    );
  }

  final SavedCopy? _copy;

  /// Whose answers are kept, on screen and on the phone.
  String? _keptFor;

  /// What the saved copy holds: the server's own rows, so it is read back
  /// exactly like a fresh answer. Pictures aren't saved.
  Map<String, Object?> _savedRows = {};

  /// Changes to the saved copy happen one after another.
  Future<void> _saving = Future.value();

  static const _savedVersion = 1;

  /// Puts back the groups from the last run, for the screens to show while
  /// the first reads are on their way or there's no signal. Call it before
  /// the first screen is drawn.
  Future<void> restoreSaved() async {
    final copy = _copy;
    if (copy == null) return;
    try {
      final text = await copy.read();
      if (text == null) return;
      final rows = jsonDecode(text) as Map<String, dynamic>;
      final me = _db.auth.currentUser?.id;
      if (me == null ||
          rows['user'] != me ||
          rows['version'] != _savedVersion) {
        _forgetSaved();
        return;
      }
      await readDevicePins();
      final at = DateTime.parse(rows['at'] as String);
      final groups = _groupsFrom(rows['groups'] as Map<String, dynamic>);
      final settings = _settingsFrom(rows['settings'] as Map<String, dynamic>);
      final rates = _ratesFrom((rows['rates'] as List).cast());
      final profile = rows['profile'] as Map<String, dynamic>?;
      keepSaved('all-groups', groups, at);
      keepSaved('settings', settings, at);
      keepSaved(
        'settle-view',
        SettleView(currency: settings.settleCurrency, rates: rates),
        at,
      );
      if (profile != null) {
        keepSaved(
          'profile',
          _profileFrom(profile, _db.auth.currentUser, null),
          at,
        );
      }
      _savedRows = rows;
    } catch (_) {
      _forgetSaved(); // Unreadable: start afresh.
    }
  }

  void _forgetSaved() {
    _savedRows = {};
    final copy = _copy;
    if (copy == null) return;
    _saving = _saving.then((_) => copy.delete()).catchError((_) {});
  }

  /// Adds fresh [rows] to the saved copy, if [user] is still signed in.
  void _save(String? user, Map<String, Object?> rows) {
    final copy = _copy;
    if (copy == null || user == null || user != _db.auth.currentUser?.id) {
      return;
    }
    _savedRows = {
      ..._savedRows,
      ...rows,
      'user': user,
      'version': _savedVersion,
    };
    final next = _savedRows;
    // Only once there is enough to open the app with.
    if (!['groups', 'settings', 'rates'].every(next.containsKey)) return;
    _saving = _saving
        .then((_) async {
          if (!identical(next, _savedRows)) return; // A newer one follows.
          final text = await compute(jsonEncode, next);
          // Signed out meanwhile: the delete is already queued behind this.
          if (identical(next, _savedRows)) await copy.write(text);
        })
        .catchError((_) {});
  }

  /// Settles once every change to the saved copy so far is done.
  @visibleForTesting
  Future<void> get savingDone => _saving;

  @override
  bool isNoSignal(Object error) =>
      super.isNoSignal(error) || error is AuthRetryableFetchException;

  final SupabaseClient _db;

  String get _uid => _db.auth.currentUser!.id;

  /// Signed picture links by bucket and path, with when they stop working.
  /// Reusing a link keeps the picture's address the same, so it comes from
  /// the image cache instead of being downloaded again on every reload.
  final _signed = <String, (ImageProvider, DateTime)>{};

  /// Decodes a photo no bigger than it is ever drawn, so a full-size picture
  /// doesn't fill the memory for a small circle. One size per bucket: each
  /// size would be downloaded separately. Receipts stay sharp for zooming.
  static ImageProvider _sized(String bucket, ImageProvider image) =>
      switch (bucket) {
        'avatars' => ResizeImage(image, width: 256),
        'group-images' => ResizeImage(image, width: 1200),
        _ => image,
      };

  /// Signed links for private storage files, by path. Missing ones are left
  /// out so a broken file never breaks a screen.
  Future<Map<String, ImageProvider>> _images(
    String bucket,
    Iterable<String?> paths,
  ) async {
    final now = DateTime.now();
    final out = <String, ImageProvider>{};
    final wanted = <String>[];
    for (final path in paths.whereType<String>().toSet()) {
      // Bundled sport covers are app assets, not files.
      if (sportFromImagePath(path) != null) continue;
      final hit = _signed['$bucket/$path'];
      // Keep using a link while it has more than an hour left.
      if (hit != null && hit.$2.difference(now) > const Duration(hours: 1)) {
        out[path] = hit.$1;
      } else {
        wanted.add(path);
      }
    }
    if (wanted.isEmpty) return out;
    try {
      const lifetime = Duration(days: 1);
      final urls = await _db.storage
          .from(bucket)
          .createSignedUrlsResult(wanted, lifetime.inSeconds);
      for (final u in urls.whereType<SignedUrlSuccess>()) {
        final image = _sized(bucket, NetworkImage(u.signedUrl));
        _signed['$bucket/${u.path}'] = (image, now.add(lifetime));
        out[u.path] = image;
      }
    } catch (_) {
      // Pictures are extras: show the rest without them.
    }
    return out;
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
    Sport? sport,
    required String currency,
    Uint8List? photo,
    DateTime? startDate,
    DateTime? endDate,
  }) async {
    final row = await _db
        .from('groups')
        .insert({
          'name': name,
          'kind': (sport?.kind ?? kind).name,
          if (sport != null) 'image_path': stockCoverPath(sport),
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
  Future<String> addMember(String groupId, String name) async {
    final row = await _db
        .from('group_members')
        .insert({'group_id': groupId, 'display_name': name})
        .select('id')
        .single();
    notifyListeners();
    return row['id'] as String;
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
  Future<MyProfile> loadProfile() => remember('profile', _fetchProfile);

  Future<MyProfile> _fetchProfile() async {
    // Ask the server, not the saved sign-in: an email change confirmed by
    // link (perhaps on another device) shows straight away. Offline, show
    // what we have. Sent together with the profile, to wait only once.
    final saved = _db.auth.currentUser;
    final me = saved?.id;
    final asked = _db.auth
        .getUser()
        .then<User?>((r) => r.user ?? saved)
        .catchError((Object _) => saved);
    final p = await _db
        .from('profiles')
        .select('display_name, avatar_path, phone, time_zone, language')
        .eq('id', _uid)
        .single();
    final path = p['avatar_path'] as String?;
    final photos = await _images('avatars', [path]);
    final user = await asked;
    _save(me, {'profile': p});
    return _profileFrom(p, user, photos[path]);
  }

  static MyProfile _profileFrom(
    Map<String, dynamic> p,
    User? user,
    ImageProvider? photo,
  ) {
    final pending = user?.newEmail;
    return MyProfile(
      name: p['display_name'] as String,
      email: user?.email,
      pendingEmail: pending != null && pending.isNotEmpty ? pending : null,
      photo: photo,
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
      emailRedirectTo: AppConfig.redirectUrl,
    );
    // Show "waiting for confirmation" right away.
    notifyListeners();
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
  Future<Set<String>> invitedMemberIds(String groupId) async {
    try {
      final rows = await _db
          .from('invitations')
          .select('member_id')
          .eq('group_id', groupId)
          .not('member_id', 'is', null)
          .isFilter('revoked_at', null);
      return {for (final r in rows) r['member_id'] as String};
    } catch (_) {
      return const {}; // Just a hint; leave it out if it can't load.
    }
  }

  @override
  Future<BookingInbox> bookingInbox(
    String groupId, {
    bool renew = false,
  }) async {
    final rows = await _db.rpc(
      'my_booking_inbox',
      params: {'p_group': groupId, 'p_new': renew},
    ) as List;
    final r = rows.first as Map<String, dynamic>;
    final imports = await _db
        .from('email_imports')
        .select(
          'received_at, from_name, subject, status, detail, expense_id, '
          'email_inboxes!inner(group_id)',
        )
        .eq('email_inboxes.group_id', groupId)
        .order('received_at', ascending: false)
        .limit(20);
    DateTime? at(Object? v) =>
        v == null ? null : DateTime.parse(v as String).toLocal();
    return BookingInbox(
      address: r['address'] as String?,
      gmailCode: r['gmail_code'] as String?,
      gmailLink: r['gmail_link'] as String?,
      gmailCodeAt: at(r['gmail_code_at']),
      lastEmailAt: at(r['last_email_at']),
      imports: [
        for (final i in imports)
          EmailImport(
            receivedAt: at(i['received_at'])!,
            status: i['status'] as String,
            fromName: i['from_name'] as String?,
            subject: i['subject'] as String?,
            detail: i['detail'] as String?,
            expenseId: i['expense_id'] as String?,
          ),
      ],
    );
  }

  @override
  Future<InvitePreview?> previewInvite(String token) async {
    final rows = await _db.rpc(
      'preview_invitation',
      params: {'invite_token': token},
    ) as List;
    if (rows.isEmpty) return null;
    final r = rows.first as Map<String, dynamic>;
    return InvitePreview(
      groupId: r['group_id'] as String,
      groupName: r['group_name'] as String,
      memberCount: (r['member_count'] as num).toInt(),
      placeholderName: r['placeholder_name'] as String?,
    );
  }

  @override
  Future<List<Member>> invitePlaceholders(String token) async {
    final rows = await _db.rpc(
      'invite_placeholders',
      params: {'invite_token': token},
    ) as List;
    return [
      for (final r in rows.cast<Map<String, dynamic>>())
        Member(id: r['member_id'] as String, name: r['display_name'] as String),
    ];
  }

  @override
  Future<String> acceptInvite(String token, {String? claimMemberId}) async {
    final preview = await previewInvite(token);
    if (preview == null) {
      throw StateError('This invite link is invalid or has expired');
    }
    await _db.rpc(
      'accept_invitation',
      params: {'invite_token': token, 'claim_member_id': ?claimMemberId},
    );
    notifyListeners();
    return preview.groupId;
  }

  @override
  Future<Uri> memberInviteLink(String memberId) async {
    final token = await _db.rpc(
      'member_invite_link',
      params: {'p_member': memberId},
    );
    return joinUri(token as String);
  }

  @override
  String? get pinAccount => _db.auth.currentUser?.id;

  @override
  Future<List<String>?> fetchPins() async {
    final row = await _db
        .from('pinned_groups')
        .select('group_ids')
        .eq('user_id', _uid)
        .maybeSingle();
    return (row?['group_ids'] as List?)?.cast<String>();
  }

  @override
  Future<void> savePins(List<String> ids) =>
      _db.from('pinned_groups').upsert({'user_id': _uid, 'group_ids': ids});

  @override
  Future<void> setGroupArchived(String groupId, bool archived) async {
    if (archived) {
      // Insert, or leave an existing row alone. A plain upsert would try to
      // update the row, which row security doesn't allow.
      await _db.from('group_archives').upsert({
        'user_id': _uid,
        'group_id': groupId,
      }, ignoreDuplicates: true);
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
  Future<void> archiveGroups(Iterable<String> groupIds) async {
    final rows = [
      for (final id in groupIds) {'user_id': _uid, 'group_id': id},
    ];
    if (rows.isEmpty) return;
    await _db.from('group_archives').upsert(rows, ignoreDuplicates: true);
    notifyListeners();
  }

  @override
  Future<void> linkCouple(String groupId, String a, String b) async {
    await _db.rpc<void>(
      'link_couple',
      params: {'p_group': groupId, 'p_a': a, 'p_b': b},
    );
    notifyListeners();
  }

  @override
  Future<void> unlinkCouple(String groupId, String memberId) async {
    await _db.rpc<void>(
      'unlink_couple',
      params: {'p_group': groupId, 'p_member': memberId},
    );
    notifyListeners();
  }

  /// Couples who settle together, by group.
  Future<Map<String, List<(String, String)>>> _couples(
    List<String> ids,
  ) async => _couplesBy(await _coupleRows(ids));

  static Map<String, List<(String, String)>> _couplesBy(_Rows rows) => {
    for (final e in _groupBy(rows).entries)
      e.key: [
        for (final r in e.value)
          (r['member_a'] as String, r['member_b'] as String),
      ],
  };

  Future<_Rows> _coupleRows(List<String> ids) async {
    try {
      return await _db
          .from('settle_couples')
          .select('group_id, member_a, member_b')
          .inFilter('group_id', ids)
          .order('created_at');
    } on PostgrestException catch (e) {
      // The table arrives with migration 20261226000023. Any other error
      // must show: without the couples the amounts would be wrong.
      if (e.code == 'PGRST205' || e.code == '42P01') return const [];
      rethrow;
    }
  }

  @override
  Future<void> leaveGroup(String groupId) async {
    await _db.rpc('leave_group', params: {'gid': groupId});
    notifyListeners();
  }

  @override
  Future<void> unarchiveGroups(Iterable<String> groupIds) async {
    final ids = groupIds.toList();
    if (ids.isEmpty) return;
    await _db
        .from('group_archives')
        .delete()
        .eq('user_id', _uid)
        .inFilter('group_id', ids);
    notifyListeners();
  }

  @override
  Future<void> deleteGroup(String groupId) async {
    // Check first: the photos can't be removed once the group is gone, and
    // must not be removed if it stays.
    final owner = await _db.rpc('is_group_owner', params: {'gid': groupId});
    if (owner != true) {
      throw StateError('Only the group\'s owner can delete it.');
    }
    await _removeGroupFiles(groupId);
    await _db.rpc('delete_group', params: {'p_group': groupId});
    notifyListeners();
  }

  /// Removes the group's cover photos and receipts. Best effort: a leftover
  /// file must not stop the group being deleted.
  Future<void> _removeGroupFiles(String groupId) async {
    Future<List<String>> files(String bucket, String folder) async {
      final out = <String>[];
      for (final f in await _db.storage.from(bucket).list(path: folder)) {
        final path = '$folder/${f.name}';
        // Folders come back without an id.
        f.id == null ? out.addAll(await files(bucket, path)) : out.add(path);
      }
      return out;
    }

    for (final bucket in ['group-images', 'receipts']) {
      try {
        final paths = await files(bucket, groupId);
        if (paths.isNotEmpty) await _db.storage.from(bucket).remove(paths);
      } catch (_) {}
    }
  }

  @override
  Future<List<BlockedPerson>> loadBlocked() =>
      remember('blocked', _fetchBlocked);

  Future<List<BlockedPerson>> _fetchBlocked() async {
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
  Future<void> report(
    ReportTarget target,
    ReportReason reason, {
    String details = '',
  }) => _db.rpc(
    'report_content',
    params: {
      'p_kind': target.kind.name,
      'p_group': target.groupId,
      'p_target': target.id,
      'p_reason': reason.name,
      'p_details': details,
    },
  );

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
  Future<List<GroupSummary>> loadGroups() => remember('groups', _fetchGroups);

  /// My memberships (groups I haven't left), with each group's row.
  Future<_Rows> _memberships() => remember(
    'memberships',
    () => _db
        .from('group_members')
        .select(
          'id, group_id, groups(id, name, kind, image_path, created_at, '
          'created_by, start_date, end_date, description)',
        )
        .eq('user_id', _uid)
        .isFilter('left_at', null),
  );

  /// Ids of the groups I archived.
  Future<Set<String>> _archivedIds() async => {
    for (final r
        in await _db
            .from('group_archives')
            .select('group_id')
            .eq('user_id', _uid))
      r['group_id'] as String,
  };

  Future<List<GroupSummary>> _fetchGroups() async {
    final mine = await _memberships();
    if (mine.isEmpty) return [];

    final groupIds = [for (final r in mine) r['group_id'] as String];
    // Independent reads go out together rather than one after another.
    final results = await Future.wait<Object>([
      _db
          .from('member_balances')
          .select('group_id, member_id, currency, balance_minor')
          .inFilter('group_id', groupIds),
      _db
          .from('group_members')
          .select('group_id')
          .inFilter('group_id', groupIds)
          .isFilter('left_at', null),
      _images('group-images', [
        for (final r in mine) (r['groups'] as Map)['image_path'] as String?,
      ]),
      _archivedIds(),
      _couples(groupIds),
    ]);
    final balanceRows = results[0] as _Rows;
    final members = results[1] as _Rows;
    final images = results[2] as Map<String, ImageProvider>;
    final archived = results[3] as Set<String>;
    final couples = results[4] as Map<String, List<(String, String)>>;
    final memberCounts = <String, int>{};
    for (final m in members) {
      final id = m['group_id'] as String;
      memberCounts[id] = (memberCounts[id] ?? 0) + 1;
    }
    final balancesByGroup = _groupBy(balanceRows);

    final groups = [
      for (final r in mine)
        GroupSummary(
          id: r['group_id'] as String,
          name: (r['groups'] as Map)['name'] as String,
          kind: GroupKind.parse((r['groups'] as Map)['kind'] as String?),
          image: images[(r['groups'] as Map)['image_path']],
          sport: sportFromImagePath(
            (r['groups'] as Map)['image_path'] as String?,
          ),
          createdAt: DateTime.parse(
            (r['groups'] as Map)['created_at'] as String,
          ),
          memberCount: memberCounts[r['group_id']] ?? 0,
          myMemberId: r['id'] as String,
          archived: archived.contains(r['group_id']),
          createdByMe: (r['groups'] as Map)['created_by'] == _uid,
          startDate: _date((r['groups'] as Map)['start_date']),
          endDate: _date((r['groups'] as Map)['end_date']),
          notes: (r['groups'] as Map)['description'] as String?,
          balances: _balanceMap(balancesByGroup[r['group_id']] ?? const []),
          couples: couples[r['group_id']] ?? const [],
        ),
    ]..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return groups;
  }

  /// Rows sorted into lists by their group_id.
  static Map<String, List<Map<String, dynamic>>> _groupBy(_Rows rows) {
    final out = <String, List<Map<String, dynamic>>>{};
    for (final r in rows) {
      (out[r['group_id'] as String] ??= []).add(r);
    }
    return out;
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
  Future<UserSettings> loadSettings() => remember('settings', _fetchSettings);

  Future<UserSettings> _fetchSettings() async {
    final me = _db.auth.currentUser?.id;
    final p = await _db
        .from('profiles')
        .select('settle_currency, settle_currency_auto')
        .eq('id', _uid)
        .single();
    _save(me, {'settings': p});
    return _settingsFrom(p);
  }

  static UserSettings _settingsFrom(Map<String, dynamic> p) => UserSettings(
    settleCurrency: p['settle_currency'] as String,
    auto: p['settle_currency_auto'] as bool,
  );

  @override
  Future<void> setSettleCurrency(String currency, {bool auto = false}) async {
    await _db
        .from('profiles')
        .update({'settle_currency': currency, 'settle_currency_auto': auto})
        .eq('id', _uid);
    notifyListeners();
  }

  @override
  Future<ExchangeRates?> loadRates() => remember('rates', _fetchRates);

  Future<ExchangeRates?> _fetchRates() async {
    final me = _db.auth.currentUser?.id;
    final rows = await _db
        .from('exchange_rates')
        .select('currency, per_usd, rate_date');
    _save(me, {'rates': rows});
    return _ratesFrom(rows);
  }

  static ExchangeRates? _ratesFrom(_Rows rows) {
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
  Future<SettleView> loadSettleView() => remember('settle-view', () async {
    final settings = loadSettings();
    final rates = loadRates();
    return SettleView(
      currency: (await settings).settleCurrency,
      rates: await rates,
      simplify: await LocalPrefs.simplifyDebts(),
    );
  });

  @override
  Future<GroupDetail> loadGroup(String groupId) {
    // Already loaded with all the others (Home and Groups load them all).
    final ready = freshGroup(groupId);
    if (ready != null) return Future.value(ready);
    return remember('group:$groupId', () async {
      final rows = await _fetchRows([groupId]);
      final found = _groupsFrom(rows, await _pictures(rows));
      if (found.isEmpty) throw StateError('This group could not be found.');
      return found.single;
    });
  }

  /// Every group in one batch of reads, instead of a separate set of reads
  /// for each group.
  @override
  Future<List<GroupDetail>> loadAllGroups() => remember('all-groups', () async {
    final me = _db.auth.currentUser?.id;
    final at = DateTime.now();
    final ids = [for (final r in await _memberships()) r['group_id'] as String];
    final rows = await _fetchRows(ids);
    _save(me, {'groups': rows, 'at': at.toUtc().toIso8601String()});
    return _groupsFrom(rows, await _pictures(rows));
  });

  static const _expenseColumns =
      'id, description, notes, category_id, currency, amount_minor, '
      'expense_date, created_at, updated_at, created_by, deleted_at, deleted_by, deleted_note, '
      'venue_name, venue_address, venue_lat, venue_lng, '
      'booking_date, booking_start, booking_end, '
      'receipts(storage_path), '
      'expense_payers(member_id, amount_minor), '
      'expense_splits(member_id, owed_minor)';

  /// The member's profile photo, when they're on squareUp365 and chose one.
  static String? _avatarPath(Map m) =>
      (m['profiles'] as Map?)?['avatar_path'] as String?;

  static String? _receiptPath(Map e) =>
      ((e['receipts'] as List?)?.firstOrNull as Map?)?['storage_path']
          as String?;

  /// The server's rows for the given groups: members, expenses, payments and
  /// balances. All the reads go out at the same time.
  Future<Map<String, dynamic>> _fetchRows(List<String> ids) async {
    if (ids.isEmpty) return {'ids': ids};
    final results = await Future.wait<Object>([
      _db
          .from('groups')
          .select(
            'id, name, kind, image_path, default_currency, created_at, '
            'created_by, start_date, end_date, description',
          )
          .inFilter('id', ids),
      _db
          .from('group_members')
          .select('id, group_id, user_id, display_name, profiles(avatar_path)')
          .inFilter('group_id', ids)
          .order('created_at'),
      _db
          .from('group_archives')
          .select('group_id')
          .eq('user_id', _uid)
          .inFilter('group_id', ids),
      // One read per group keeps each group's latest 200 expenses, as a
      // single read across groups could cut a busy group short.
      Future.wait([
        for (final id in ids)
          _db
              .from('expenses')
              .select(_expenseColumns)
              .eq('group_id', id)
              .order('expense_date', ascending: false)
              .order('created_at', ascending: false)
              .limit(200),
      ]),
      _db
          .from('payments')
          .select(
            'id, group_id, from_member_id, to_member_id, currency, '
            'amount_minor, paid_on, created_at',
          )
          .inFilter('group_id', ids)
          .isFilter('deleted_at', null)
          .order('paid_on', ascending: false),
      _db
          .from('member_balances')
          .select('group_id, member_id, currency, balance_minor')
          .inFilter('group_id', ids),
      _coupleRows(ids),
    ]);
    return {
      'ids': ids,
      'groups': results[0],
      'members': results[1],
      'archives': results[2],
      'expenses': {
        for (final (i, rows) in (results[3] as List<_Rows>).indexed)
          ids[i]: rows,
      },
      'payments': results[4],
      'balances': results[5],
      'couples': results[6],
    };
  }

  static _Rows _rowsOf(Object? rows) => ((rows as List?) ?? const []).cast();

  /// The pictures those rows mention: covers, receipts and profile photos.
  Future<List<Map<String, ImageProvider>>> _pictures(
    Map<String, dynamic> rows,
  ) => Future.wait([
    _images('group-images', [
      for (final g in _rowsOf(rows['groups'])) g['image_path'] as String?,
    ]),
    _images('receipts', [
      for (final list in ((rows['expenses'] as Map?) ?? const {}).values)
        for (final e in _rowsOf(list)) _receiptPath(e),
    ]),
    _images('avatars', [
      for (final m in _rowsOf(rows['members'])) _avatarPath(m),
    ]),
  ]);

  /// The groups in [rows], newest first, fresh or from the saved copy. A
  /// saved copy has no [pictures]: people show as initials.
  List<GroupDetail> _groupsFrom(
    Map<String, dynamic> rows, [
    List<Map<String, ImageProvider>> pictures = const [{}, {}, {}],
  ]) {
    final ids = (rows['ids'] as List).cast<String>();
    final membersBy = _groupBy(_rowsOf(rows['members']));
    final archived = {
      for (final r in _rowsOf(rows['archives'])) r['group_id'] as String,
    };
    final expensesBy = {
      for (final e in ((rows['expenses'] as Map?) ?? const {}).entries)
        e.key as String: _rowsOf(e.value),
    };
    final paymentsBy = _groupBy(_rowsOf(rows['payments']));
    final balancesBy = _groupBy(_rowsOf(rows['balances']));
    final couplesBy = _couplesBy(_rowsOf(rows['couples']));

    final byId = {
      for (final g in _rowsOf(rows['groups'])) g['id'] as String: g,
    };
    return [
      for (final id in ids)
        if (byId[id] case final group?)
          _detail(
            group,
            memberRows: membersBy[id] ?? const [],
            archived: archived.contains(id),
            expenseRows: expensesBy[id] ?? const [],
            paymentRows: paymentsBy[id] ?? const [],
            balanceRows: balancesBy[id] ?? const [],
            couples: couplesBy[id] ?? const [],
            groupImages: pictures[0],
            receipts: pictures[1],
            avatars: pictures[2],
          ),
    ]..sort((a, b) => b.summary.createdAt.compareTo(a.summary.createdAt));
  }

  GroupDetail _detail(
    Map<String, dynamic> group, {
    required List<Map<String, dynamic>> memberRows,
    required bool archived,
    required List<Map<String, dynamic>> expenseRows,
    required List<Map<String, dynamic>> paymentRows,
    required List<Map<String, dynamic>> balanceRows,
    required List<(String, String)> couples,
    required Map<String, ImageProvider> groupImages,
    required Map<String, ImageProvider> receipts,
    required Map<String, ImageProvider> avatars,
  }) {
    final groupId = group['id'] as String;
    // Oldest member first, so colour slots stay put as people join.
    final members = [
      for (final (i, m) in memberRows.indexed)
        Member(
          id: m['id'] as String,
          name: m['display_name'] as String,
          userId: m['user_id'] as String?,
          isMe: m['user_id'] == _uid,
          colorSlot: i,
          photo: avatars[_avatarPath(m)],
        ),
    ];
    final me = members.where((m) => m.isMe).firstOrNull;
    Member byId(String id) => members.firstWhere((m) => m.id == id);
    final balances = _balanceMap(balanceRows);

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
        payers: [for (final p in payers) byId(p['member_id'] as String)],
        paidMinor: {
          for (final p in payers)
            p['member_id'] as String: (p['amount_minor'] as num).toInt(),
        },
        owedMinor: {
          for (final s in splits)
            s['member_id'] as String: (s['owed_minor'] as num).toInt(),
        },
        myShare: Money(
          sumFor(payers, 'amount_minor', me?.id) -
              sumFor(splits, 'owed_minor', me?.id),
          currency,
        ),
        peopleCount: splits.length,
        myCost: sumFor(splits, 'owed_minor', me?.id),
        notes: e['notes'] as String?,
        receipt: receipts[_receiptPath(e)],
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
        image: groupImages[group['image_path']],
        sport: sportFromImagePath(group['image_path'] as String?),
        memberCount: members.length,
        createdAt: DateTime.parse(group['created_at'] as String),
        balances: balances,
        couples: couples,
        myMemberId: me?.id,
        archived: archived,
        createdByMe: group['created_by'] == _uid,
        startDate: _date(group['start_date']),
        endDate: _date(group['end_date']),
        notes: group['description'] as String?,
        lastActivityAt:
            [
              // Adding, editing or deleting an expense, or recording a
              // payment, all count: whatever settles a group brings it up
              // to just under the pinned ones.
              for (final e in expenseRows) ...[
                _timestamp(e['created_at']),
                _timestamp(e['updated_at']),
              ],
              for (final p in paymentRows) _timestamp(p['created_at']),
            ].nonNulls.fold<DateTime?>(
              null,
              (a, b) => a == null || b.isAfter(a) ? b : a,
            ),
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
  Future<ExpenseSplit> loadExpenseSplit(
    String groupId,
    String expenseId,
  ) async {
    final r = await _db
        .from('expenses')
        .select(
          'id, description, currency, amount_minor, split_method, '
          'expense_payers(member_id, amount_minor), '
          'expense_splits(member_id, owed_minor, percent_bp, shares)',
        )
        .eq('id', expenseId)
        .single();
    final method = SplitMethod.values.byName(r['split_method'] as String);
    final splits = (r['expense_splits'] as List).cast<Map<String, dynamic>>();
    return ExpenseSplit(
      expenseId: expenseId,
      description: r['description'] as String,
      amount: Money(
        (r['amount_minor'] as num).toInt(),
        r['currency'] as String,
      ),
      method: method,
      paid: {
        for (final p
            in (r['expense_payers'] as List).cast<Map<String, dynamic>>())
          p['member_id'] as String: (p['amount_minor'] as num).toInt(),
      },
      owed: {
        for (final s in splits)
          s['member_id'] as String: (s['owed_minor'] as num).toInt(),
      },
      inputs: {
        for (final s in splits)
          if ((method == SplitMethod.percentage
                  ? s['percent_bp']
                  : method == SplitMethod.shares
                  ? s['shares']
                  : null)
              case final num v)
            s['member_id'] as String: v.toInt(),
      },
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
    // save_expense rewrites the whole expense, so send everything else back
    // exactly as it is (venue, booking, notes...) with the new split.
    final r = await _db
        .from('expenses')
        .select('*, expense_payers(member_id, amount_minor)')
        .eq('id', expenseId)
        .single();
    await _db.rpc(
      'save_expense',
      params: {
        'payload': {
          'id': expenseId,
          'version': r['version'],
          'description': r['description'],
          'notes': r['notes'],
          'category_id': r['category_id'],
          'amount_minor': r['amount_minor'],
          'split_method': method.name,
          'expense_date': r['expense_date'],
          'venue_name': r['venue_name'],
          'venue_address': r['venue_address'],
          'venue_lat': r['venue_lat'],
          'venue_lng': r['venue_lng'],
          'booking_date': r['booking_date'],
          'booking_start': r['booking_start'],
          'booking_end': r['booking_end'],
          'payers': r['expense_payers'],
          'splits': [
            for (final s in owed.entries)
              {
                'member_id': s.key,
                'owed_minor': s.value,
                if (method == SplitMethod.percentage)
                  'percent_bp': inputs[s.key],
                if (method == SplitMethod.shares) 'shares': inputs[s.key],
              },
          ],
        },
      },
    );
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
    PaymentMethod? method,
  }) async {
    final row = {
      'group_id': groupId,
      'from_member_id': fromMemberId,
      'to_member_id': toMemberId,
      'currency': amount.currency,
      'amount_minor': amount.minor,
    };
    try {
      await _db.from('payments').insert({...row, 'method': ?method?.name});
    } on PostgrestException catch (e) {
      // The method column arrives with migration 20261219000013. Until it
      // is applied, still record the payment.
      if (method == null || e.code != 'PGRST204') rethrow;
      await _db.from('payments').insert(row);
    }
    notifyListeners();
  }

  @override
  Future<void> recordSettlement({
    required List<SettlementPayment> payments,
    required SettleNotice notice,
    PaymentMethod? method,
  }) async {
    try {
      // All the payments in one go, plus the breakdown the server sends to
      // everyone it touches (migration 20261219000017).
      await _db.rpc<void>(
        'record_settlement',
        params: {
          'p_payments': [
            for (final p in payments)
              {
                'group_id': p.groupId,
                'from_member_id': p.fromMemberId,
                'to_member_id': p.toMemberId,
                'currency': p.amount.currency,
                'amount_minor': p.amount.minor,
              },
          ],
          'p_details': notice.toJson(),
          'p_notify': notice.notify(me: _uid).toList(),
          'p_method': method?.name,
        },
      );
      notifyListeners();
    } on PostgrestException catch (e) {
      // Not on the server yet: save the payments the old way.
      if (e.code != 'PGRST202') rethrow;
      await super.recordSettlement(
        payments: payments,
        notice: notice,
        method: method,
      );
    }
  }

  // ---------------------------------------------------------------- payouts

  @override
  Future<List<PayoutMethod>> loadPayoutMethods(String userId) =>
      remember('payouts:$userId', () => _fetchPayouts(userId));

  Future<List<PayoutMethod>> _fetchPayouts(String userId) async {
    final list = <PayoutMethod>[];
    try {
      // Monzo / Revolut / PayPal usernames: readable by active group mates.
      final rows = await _db
          .from('payout_methods')
          .select('kind, handle')
          .eq('user_id', userId);
      list.addAll([for (final r in rows) ?PayoutMethod.fromRow(r)]);
    } on PostgrestException {
      // Table not there yet: nothing saved.
    }
    try {
      // Bank details are encrypted and only come back to their owner or to
      // someone who currently owes them (migration 20261219000014).
      final bank = await _db.rpc<List<dynamic>>(
        'bank_details_for',
        params: {'p_user': userId},
      );
      for (final r in bank.cast<Map<String, dynamic>>()) {
        list.add(
          PayoutMethod.bank(
            accountName: r['account_name'] as String,
            sortCode: r['sort_code'] as String,
            accountNumber: r['account_number'] as String,
          ),
        );
      }
    } on PostgrestException {
      // Function not there yet.
    }
    list.sort((a, b) => a.kind.index.compareTo(b.kind.index));
    return list;
  }

  @override
  Future<List<PayoutMethod>> loadMyPayoutMethods() => loadPayoutMethods(_uid);

  @override
  Future<void> savePayoutMethod(PayoutMethod method) async {
    if (method.kind == PayoutKind.bank) {
      await _db.rpc<void>(
        'set_my_bank_details',
        params: {
          'p_account_name': method.accountName,
          'p_sort_code': method.sortCode,
          'p_account_number': method.accountNumber,
        },
      );
    } else {
      await _db.from('payout_methods').upsert({
        'user_id': _uid,
        'kind': method.kind.name,
        'handle': method.handle,
      });
    }
    notifyListeners();
  }

  @override
  Future<void> removePayoutMethod(PayoutKind kind) async {
    if (kind == PayoutKind.bank) {
      await _db.rpc<void>('clear_my_bank_details');
    } else {
      await _db
          .from('payout_methods')
          .delete()
          .eq('user_id', _uid)
          .eq('kind', kind.name);
    }
    notifyListeners();
  }

  // ---------------------------------------------------------------- notifications

  @override
  Future<List<AppNotification>> loadNotifications() =>
      remember('notifications', _fetchNotifications);

  Future<List<AppNotification>> _fetchNotifications() async {
    final groups = await loadAllGroups();
    if (groups.isEmpty) return [];
    final ids = [for (final g in groups) g.summary.id];
    final (clearedAt, dismissed) = await _clearedNotifications();
    var query = _db
        .from('activity')
        .select('id, group_id, actor_id, kind, summary, created_at')
        .inFilter('group_id', ids)
        .inFilter('kind', AppNotification.kinds.toList())
        .neq('actor_id', _uid);
    if (clearedAt != null) {
      query = query.gt('created_at', clearedAt.toUtc().toIso8601String());
    }
    final results = await Future.wait<_Rows>([
      query.order('created_at', ascending: false).limit(100),
      _db
          .from('activity_reads')
          .select('group_id, last_read_at')
          .eq('user_id', _uid),
    ]);
    final readAt = {
      for (final r in results[1])
        r['group_id'] as String: DateTime.parse(r['last_read_at'] as String),
    };
    final byId = {for (final g in groups) g.summary.id: g};
    return [
      for (final r in results[0])
        if (byId[r['group_id']] case final g?
            when !g.summary.hidden && !dismissed.contains('${r['id']}'))
          notificationFromRow(r, g, readAt[g.summary.id]),
    ];
  }

  /// When I last pressed Clear all, and the ones I cleared one by one.
  Future<(DateTime?, Set<String>)> _clearedNotifications() async {
    try {
      final results = await Future.wait<Object?>([
        _db
            .from('profiles')
            .select('notifications_cleared_at')
            .eq('id', _uid)
            .single(),
        _db
            .from('notification_dismissals')
            .select('activity_id')
            .eq('user_id', _uid),
      ]);
      final at =
          (results[0]! as Map<String, dynamic>)['notifications_cleared_at']
              as String?;
      return (
        at == null ? null : DateTime.parse(at),
        {for (final r in results[1]! as _Rows) '${r['activity_id']}'},
      );
    } on PostgrestException {
      // Arrives with migration 20261220000019.
      return (null, <String>{});
    }
  }

  @override
  Future<void> dismissNotification(String id) async {
    await _db.from('notification_dismissals').upsert({
      'user_id': _uid,
      'activity_id': int.parse(id),
    }, ignoreDuplicates: true);
    notifyOnly(['notifications']);
  }

  @override
  Future<void> clearNotifications() async {
    await _db.rpc('clear_notifications');
    notifyOnly(['notifications']);
  }

  @override
  Future<void> markAllRead() async {
    final groups = await _memberships();
    await Future.wait([
      for (final r in groups)
        _db.rpc('mark_group_read', params: {'p_group': r['group_id']}),
    ]);
    notifyOnly(['notifications']);
  }

  @override
  Future<NotifySettings> loadNotifySettings() =>
      remember('notify-settings', () async {
        Map<String, dynamic> p;
        try {
          p = await _db
              .from('profiles')
              .select('notify_expenses, notify_payments, notify_email')
              .eq('id', _uid)
              .single();
        } on PostgrestException {
          // notify_email arrives with migration 20261219000017.
          p = await _db
              .from('profiles')
              .select('notify_expenses, notify_payments')
              .eq('id', _uid)
              .single();
        }
        return NotifySettings(
          expenses: p['notify_expenses'] as bool,
          payments: p['notify_payments'] as bool,
          email: p['notify_email'] as bool? ?? true,
        );
      });

  @override
  Future<void> setNotifySettings({
    bool? expenses,
    bool? payments,
    bool? email,
  }) async {
    final changes = {
      'notify_expenses': ?expenses,
      'notify_payments': ?payments,
      'notify_email': ?email,
      // One switch covers settle-ups and people joining.
      'notify_members': ?payments,
    };
    if (changes.isEmpty) return;
    await _db.from('profiles').update(changes).eq('id', _uid);
    notifyOnly(['notify-settings']);
  }

  @override
  Future<void> registerPushDevice(String token, String platform) async {
    await _db.rpc(
      'register_push_device',
      params: {'p_token': token, 'p_platform': platform},
    );
  }
}

/// Turns an activity row into a bell entry, naming people as the group
/// knows them. [lastRead] is when I last cleared the bell for this group.
AppNotification notificationFromRow(
  Map<String, dynamic> row,
  GroupDetail group,
  DateTime? lastRead,
) {
  final summary = (row['summary'] as Map?) ?? const {};
  final at = DateTime.parse(row['created_at'] as String);
  String? memberName(Object? memberId) =>
      group.members.where((m) => m.id == memberId).firstOrNull?.name;
  final actorId = row['actor_id'] as String?;
  final actor =
      group.members.where((m) => m.userId == actorId).firstOrNull?.name ??
      summary['display_name'] as String? ??
      'Someone';
  final minor = summary['amount_minor'];
  final currency = summary['currency'] as String?;
  return AppNotification(
    id: '${row['id']}',
    kind: row['kind'] as String,
    groupId: group.summary.id,
    groupName: group.summary.name,
    actorName: actor,
    at: at,
    description: summary['description'] as String?,
    amount: minor is num && currency != null
        ? Money(minor.toInt(), currency)
        : null,
    otherName: memberName(summary['to_member_id']),
    unread: lastRead == null || at.isAfter(lastRead),
  );
}
