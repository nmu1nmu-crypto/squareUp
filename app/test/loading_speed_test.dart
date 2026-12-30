import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:squared/src/data/models.dart';
import 'package:squared/src/data/supabase_repository.dart';
import 'package:squared/src/widgets/common.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const _me = '00000000-0000-0000-0000-000000000001';
const _groups = 8;
const _expenses = 60;

/// A pretend server: every answer takes [trip], so the time a screen needs
/// shows how many answers it waits for one after another.
class _Server {
  static const trip = Duration(milliseconds: 100);
  final paths = <String>[];

  /// How many answers had to arrive one after another: a request starting
  /// once some answers are in waits behind the longest of those.
  int longestChain = 0;
  int _answered = 0;

  Future<http.Response> call(http.Request r) async {
    paths.add(r.url.path);
    final chain = _answered + 1;
    await Future<void>.delayed(trip);
    if (chain > _answered) _answered = chain;
    longestChain = _answered;
    return http.Response(
      jsonEncode(_answer(r)),
      200,
      request: r,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );
  }

  Object? _answer(http.Request r) {
    final path = r.url.path;
    Map<String, Object?> group(int g) => {
      'id': 'g$g',
      'name': 'Group $g',
      'kind': 'trip',
      'image_path': null,
      'default_currency': 'GBP',
      'created_at': '2026-12-0${g + 1}T10:00:00Z',
      'created_by': _me,
      'start_date': null,
      'end_date': null,
      'description': null,
    };
    if (path.contains('/object/sign/')) {
      final paths = (jsonDecode(r.body) as Map)['paths'] as List;
      return [
        for (final p in paths)
          {'path': p, 'signedURL': '/object/sign/avatars/$p?token=t'},
      ];
    }
    switch (path.split('/').last) {
      case 'user':
        return _user;
      case 'profiles':
        return {
          'display_name': 'Naeem',
          'avatar_path': 'me/a.jpg',
          'phone': null,
          'time_zone': null,
          'language': 'en',
          'settle_currency': 'GBP',
          'settle_currency_auto': false,
        };
      case 'group_members':
        if (r.url.queryParameters['select']!.contains('groups(')) {
          return [
            for (var g = 0; g < _groups; g++)
              {'id': 'g$g-m0', 'group_id': 'g$g', 'groups': group(g)},
          ];
        }
        return [
          for (var g = 0; g < _groups; g++)
            for (var m = 0; m < 5; m++)
              {
                'id': 'g$g-m$m',
                'group_id': 'g$g',
                'user_id': m == 0 ? _me : null,
                'display_name': 'Person $m',
                'profiles': m == 0 ? {'avatar_path': 'me/a.jpg'} : null,
              },
        ];
      case 'groups':
        return [for (var g = 0; g < _groups; g++) group(g)];
      case 'expenses':
        final g = r.url.queryParameters['group_id']!.substring(3);
        return [
          for (var e = 0; e < _expenses; e++)
            {
              'id': '$g-e$e',
              'description': 'Dinner $e',
              'category_id': 'food',
              'currency': 'GBP',
              'amount_minor': 5000,
              'expense_date': '2026-12-10',
              'created_at': '2026-12-10T10:00:00Z',
              'updated_at': '2026-12-10T10:00:00Z',
              'created_by': _me,
              'receipts': <Object>[],
              'expense_payers': [
                {'member_id': '$g-m${e % 5}', 'amount_minor': 5000},
              ],
              'expense_splits': [
                for (var m = 0; m < 5; m++)
                  {'member_id': '$g-m$m', 'owed_minor': 1000},
              ],
            },
        ];
      case 'pinned_groups':
        return {'group_ids': <String>[]};
      default:
        return <Object>[];
    }
  }
}

const _user = {
  'id': _me,
  'aud': 'authenticated',
  'email': 'n@example.com',
  'created_at': '2026-12-01T00:00:00Z',
  'app_metadata': <String, Object?>{},
  'user_metadata': <String, Object?>{},
};

Future<(SupabaseRepository, _Server)> _signedIn() async {
  SharedPreferences.setMockInitialValues({});
  final server = _Server();
  final client = SupabaseClient(
    'http://localhost:1',
    'key',
    httpClient: MockClient(server.call),
    authOptions: const AuthClientOptions(autoRefreshToken: false),
  );
  String part(Object o) =>
      base64Url.encode(utf8.encode(jsonEncode(o))).replaceAll('=', '');
  const expires = 4102444800; // 2100
  await client.auth.recoverSession(
    jsonEncode({
      'access_token':
          '${part({'alg': 'HS256', 'typ': 'JWT'})}.'
          '${part({'sub': _me, 'exp': expires})}.c2ln',
      'refresh_token': 'r',
      'token_type': 'bearer',
      'expires_in': 3600,
      'expires_at': expires,
      'user': _user,
    }),
  );
  await Future<void>.delayed(Duration.zero);
  return (SupabaseRepository(client), server);
}

void main() {
  test('the reads for Home wait for at most three answers in a row', () async {
    final (repo, server) = await _signedIn();
    // The same reads, in the same order, as HomeScreen.
    final groups = repo.loadAllGroups();
    final view = repo.loadSettleView();
    final profile = repo.loadProfile();
    await repo.pinnedGroups();
    await (groups, view, profile).wait;
    // Memberships, then the groups, then their pictures. Four or more means
    // something new is queuing behind another read.
    expect(server.longestChain, lessThanOrEqualTo(3));
  });

  test('profile photos are decoded small', () async {
    final (repo, _) = await _signedIn();
    final photo = (await repo.loadProfile()).photo;
    expect(photo, isA<ResizeImage>());
    expect((photo! as ResizeImage).width, 256);
  });

  test('old answers are shown, but never handed out as new', () async {
    final (repo, server) = await _signedIn();
    await repo.loadAllGroups();
    repo.refresh();
    // Something to show straight away...
    expect(repo.loadedAllGroups, hasLength(_groups));
    expect(repo.loadedGroup('g1')?.summary.name, 'Group 1');
    // ...while the group itself is fetched again.
    final before = server.paths.length;
    final loading = repo.loadGroup('g1');
    expect(repo.loadedGroup('g1'), isNotNull);
    await loading;
    expect(server.paths.length, greaterThan(before));
  });

  test('after a write nothing old is shown', () async {
    final (repo, _) = await _signedIn();
    await repo.loadAllGroups();
    await repo.setGroupNotes('g1', 'Flat 2');
    expect(repo.loadedAllGroups, isNull);
    expect(repo.loadedGroup('g1'), isNull);
  });

  testWidgets('a small cover decodes a small picture', (tester) async {
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    Future<ImageProvider> cover(Size size) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Center(
            child: SizedBox.fromSize(
              size: size,
              child: const GroupCover(kind: GroupKind.trip),
            ),
          ),
        ),
      );
      return tester.widget<Image>(find.byType(Image)).image;
    }

    expect((await cover(const Size(76, 66)) as ResizeImage).width, 500);
    expect(await cover(const Size(390, 300)), isNot(isA<ResizeImage>()));
  });
}
