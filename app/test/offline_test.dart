import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' show ClientException;
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:squared/src/app.dart';
import 'package:squared/src/auth/auth_service.dart';
import 'package:squared/src/data/demo_repository.dart';
import 'package:squared/src/data/models.dart';
import 'package:squared/src/data/saved_copy.dart';
import 'package:squared/src/data/saved_copy_file.dart';
import 'package:squared/src/data/settle_view.dart';
import 'package:squared/src/widgets/no_signal_bar.dart';

import 'support/fake_server.dart';

class _Copy implements SavedCopy {
  String? text;
  @override
  Future<String?> read() async => text;
  @override
  Future<void> write(String t) async => text = t;
  @override
  Future<void> delete() async => text = null;
}

/// A first run of the app with signal, leaving a copy behind.
Future<_Copy> _firstRun() async {
  final copy = _Copy();
  final (repo, _) = await signedIn(saved: copy);
  await (repo.showAllGroups(), repo.showSettleView(), repo.showProfile()).wait;
  await repo.savingDone;
  expect(copy.text, isNotNull);
  return copy;
}

class _DemoOffline extends DemoRepository {
  bool offline = false;
  void restore(List<GroupDetail> groups, SettleView view, DateTime at) {
    keepSaved('all-groups', groups, at);
    keepSaved('settle-view', view, at);
  }

  void _check() {
    if (offline) throw ClientException('No signal');
  }

  @override
  Future<List<GroupDetail>> loadAllGroups() async {
    _check();
    return super.loadAllGroups();
  }

  @override
  Future<GroupDetail> loadGroup(String id) async {
    _check();
    return super.loadGroup(id);
  }
}

void main() {
  test('opens without signal, with the same figures as before', () async {
    final copy = await _firstRun();
    final (online, _) = await signedIn();
    final before = await online.loadAllGroups();

    final (repo, _) = await signedIn(
      using: FakeServer()..offline = true,
      saved: copy,
    );
    await repo.restoreSaved();
    // There before anything is asked of the server.
    expect(repo.loadedAllGroups, hasLength(groupCount));
    expect(repo.loadedSettleView?.currency, 'GBP');
    expect(repo.loadedProfile?.name, 'Naeem');
    expect(repo.loadedPinnedGroups, isNotNull);

    final groups = await repo.showAllGroups();
    for (final (i, g) in groups.indexed) {
      expect(g.summary.id, before[i].summary.id);
      expect(g.balances, before[i].balances);
      expect(
        [for (final e in g.expenses) (e.id, e.amount.minor, e.myShare.minor)],
        [
          for (final e in before[i].expenses)
            (e.id, e.amount.minor, e.myShare.minor),
        ],
      );
    }
    expect((await repo.showGroup('g1')).summary.name, 'Group 1');
    expect(await repo.showActivity(), isNotEmpty);
    expect(repo.showingSavedFrom.value, isNotNull);
    // Anything that acts on the figures still hears there's no signal.
    await expectLater(repo.loadAllGroups(), throwsA(anything));
  });

  test('back in signal, the real figures take over', () async {
    final copy = await _firstRun();
    final (repo, server) = await signedIn(
      using: FakeServer()..offline = true,
      saved: copy,
    );
    await repo.restoreSaved();
    await repo.showAllGroups();
    expect(repo.showingSavedFrom.value, isNotNull);
    server.offline = false;
    repo.refresh();
    await repo.showAllGroups();
    expect(repo.showingSavedFrom.value, isNull);
    expect(server.paths, contains('/rest/v1/expenses'));
  });

  test('signing out removes the copy', () async {
    final copy = await _firstRun();
    final (repo, _) = await signedIn(saved: copy);
    await repo.restoreSaved();
    await signOutOf(repo);
    await repo.savingDone;
    expect(copy.text, isNull);
    expect(repo.loadedAllGroups, isNull);
  });

  test('an answer arriving after signing out is not saved', () async {
    final copy = await _firstRun();
    final (repo, _) = await signedIn(saved: copy);
    final late = repo.loadAllGroups().then<void>((_) {}, onError: (_) {});
    await signOutOf(repo);
    await late;
    await Future<void>.delayed(const Duration(milliseconds: 300));
    await repo.savingDone;
    expect(copy.text, isNull);
  });

  test("someone else never sees the last person's copy", () async {
    final copy = await _firstRun();
    final (repo, _) = await signedIn(
      saved: copy,
      user: '00000000-0000-0000-0000-000000000002',
    );
    await repo.restoreSaved();
    await repo.savingDone;
    expect(repo.loadedAllGroups, isNull);
    expect(copy.text, isNull);
  });

  test('a damaged copy is thrown away', () async {
    final copy = _Copy()..text = '{"user": "';
    final (repo, _) = await signedIn(saved: copy);
    await repo.restoreSaved();
    await repo.savingDone;
    expect(copy.text, isNull);
    expect(repo.loadedAllGroups, isNull);
  });

  test('the file on the phone is written, replaced and removed', () async {
    final folder = await Directory.systemTemp.createTemp('saved-copy');
    addTearDown(() => folder.delete(recursive: true));
    final copy = FileSavedCopy(folder);
    expect(await copy.read(), isNull);
    await copy.write('one');
    await copy.write('two');
    expect(await copy.read(), 'two');
    expect(folder.listSync(), hasLength(1));
    await copy.delete();
    expect(folder.listSync(), isEmpty);
  });

  test('says when the figures are from', () {
    final now = DateTime(2026, 12, 30, 18);
    expect(savedWhen(DateTime(2026, 12, 30, 9, 5), now), 'figures from 09:05');
    expect(
      savedWhen(DateTime(2026, 12, 29, 21), now),
      'figures from 29/12 at 21:00',
    );
  });

  testWidgets('Home shows the saved groups and a bar until there is signal', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final demo = DemoRepository();
    // A chosen currency, so Home doesn't switch to the test phone's.
    final repo = _DemoOffline();
    await repo.setSettleCurrency('GBP');
    repo.offline = true;
    repo.restore(
      await demo.loadAllGroups(),
      await demo.loadSettleView(),
      DateTime(2026, 12, 29, 21),
    );
    await tester.pumpWidget(
      SquaredApp(auth: DemoAuthService()..enterDemo(), repository: repo),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('home-list')), findsOneWidget);
    expect(find.textContaining('Something went wrong'), findsNothing);
    expect(find.byKey(const Key('no-signal-bar')), findsOneWidget);

    repo.offline = false;
    await tester.pump(const Duration(seconds: 21)); // It retries by itself.
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('no-signal-bar')), findsNothing);
    expect(find.byKey(const Key('home-list')), findsOneWidget);
  });
}
