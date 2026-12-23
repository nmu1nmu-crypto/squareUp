import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:squared/src/data/demo_repository.dart';
import 'package:squared/src/data/models.dart';
import 'package:squared/src/data/repository.dart';
import 'package:squared_core/squared_core.dart';

import 'free_features_test.dart' show start;

/// The server's side of pins: one list per account.
class _Server {
  final pins = <String, List<String>>{};
  bool offline = false;

  /// Holds back answers to reads until completed.
  Completer<void>? slowRead;
}

/// One device signed in to [account].
class _Device extends DemoRepository {
  _Device(this.server, this.account);
  final _Server server;
  String? account;

  @override
  String? get pinAccount => account;

  @override
  Future<List<String>?> fetchPins() async {
    if (server.offline) throw Exception('offline');
    final saved = server.pins[account];
    await server.slowRead?.future;
    return saved;
  }

  @override
  Future<void> savePins(List<String> ids) async {
    if (server.offline) throw Exception('offline');
    server.pins[account!] = [...ids];
  }

  /// Coming back to the app: read everything again.
  Future<List<String>> reopen() {
    refresh();
    return pinnedGroups();
  }
}

/// A different device has its own storage.
void _otherDevice([Map<String, Object> stored = const {}]) =>
    SharedPreferences.setMockInitialValues(stored);

void main() {
  setUp(_otherDevice);

  group('pins follow the account', () {
    test('pinned on one device, shown on another', () async {
      final server = _Server();
      final phone = _Device(server, 'naeem');
      await phone.pinnedGroups();
      await phone.setPinned('golf', true);
      await phone.setPinned('padel', true);
      expect(server.pins['naeem'], ['padel', 'golf']);

      _otherDevice();
      final mac = _Device(server, 'naeem');
      expect(await mac.pinnedGroups(), ['padel', 'golf']);
      expect(mac.showPinHint, isFalse);

      // Unpinning there reaches the first one too.
      await mac.setPinned('padel', false);
      expect(await phone.reopen(), ['golf']);
    });

    test('pins from before the update are kept and saved', () async {
      _otherDevice({
        'pinned_groups': ['padel', 'golf'],
      });
      final server = _Server();
      expect(await _Device(server, 'naeem').pinnedGroups(), ['padel', 'golf']);
      expect(server.pins['naeem'], ['padel', 'golf']);
    });

    test('a second device with its own old pins adds them once', () async {
      final server = _Server()..pins['naeem'] = ['padel', 'golf'];
      _otherDevice({
        'pinned_groups': ['tennis', 'padel'],
      });
      final mac = _Device(server, 'naeem');
      expect(await mac.pinnedGroups(), ['padel', 'golf', 'tennis']);
      expect(server.pins['naeem'], ['padel', 'golf', 'tennis']);

      // After that the account's list wins, so an unpin elsewhere stays.
      server.pins['naeem'] = ['golf'];
      expect(await mac.reopen(), ['golf']);
    });

    test('a pin made with no signal is sent later', () async {
      final server = _Server()..pins['naeem'] = ['golf'];
      final phone = _Device(server, 'naeem');
      await phone.pinnedGroups();
      server.offline = true;
      await phone.setPinned('padel', true);
      expect(await phone.reopen(), ['padel', 'golf']);
      expect(server.pins['naeem'], ['golf']);

      server.offline = false;
      expect(await phone.reopen(), ['padel', 'golf']);
      expect(server.pins['naeem'], ['padel', 'golf']);
    });

    test('pinning before the first sync keeps the account\'s pins', () async {
      final server = _Server()
        ..pins['naeem'] = ['golf']
        ..offline = true;
      final mac = _Device(server, 'naeem');
      await mac.pinnedGroups();
      await mac.setPinned('padel', true);
      server.offline = false;
      expect(await mac.reopen(), ['golf', 'padel']);
      expect(server.pins['naeem'], ['golf', 'padel']);
    });

    test('a slow answer does not undo a newer pin', () async {
      final server = _Server()..pins['naeem'] = ['golf'];
      final phone = _Device(server, 'naeem');
      await phone.pinnedGroups();

      server.slowRead = Completer();
      final reading = phone.reopen();
      await pumpEventQueue();
      await phone.setPinned('padel', true);
      server.slowRead!.complete();
      expect(await reading, ['padel', 'golf']);
      expect(server.pins['naeem'], ['padel', 'golf']);
    });

    test('someone else signing in here gets only their own', () async {
      final server = _Server()..pins['sam'] = ['ski'];
      final phone = _Device(server, 'naeem');
      await phone.pinnedGroups();
      await phone.setPinned('padel', true);

      phone.account = 'sam';
      expect(phone.loadedPinnedGroups, isNull);
      expect(await phone.reopen(), ['ski']);
      expect(server.pins, {
        'naeem': ['padel'],
        'sam': ['ski'],
      });
    });
  });

  testWidgets('Home lists every group with money owed, not just four', (
    tester,
  ) async {
    final repo = await start(tester);
    // Newer groups push the older ones, some still owing, past fourth place.
    for (var i = 0; i < 6; i++) {
      final id = await repo.createGroup(
        name: 'New $i',
        kind: GroupKind.friends,
        currency: 'GBP',
      );
      if (i == 5) continue;
      final member = await repo.addMember(id, 'Sam');
      final me = (await repo.loadGroup(id)).me!.id;
      await repo.addExpense(
        NewExpense(
          groupId: id,
          description: 'Coffee',
          currency: 'GBP',
          amountMinor: 300,
          method: SplitMethod.equal,
          categoryId: 'general',
          paid: {me: 300},
          owed: {member: 300},
        ),
      );
    }
    await tester.pumpAndSettle();

    final all = await repo.loadAllGroups();
    final owing = all.where((g) => !g.summary.allSquare).toList();
    expect(owing.length, greaterThan(5));

    final shown = homeGroups(all, const []);
    expect(shown, containsAll(owing));
    // A settled group far down stays off Home until it is pinned.
    final party = all.firstWhere((g) => g.summary.name == 'Christmas Party');
    expect(shown, isNot(contains(party)));
    expect(homeGroups(all, [party.summary.id]).first, party);

    // The last one really is on the page.
    await tester.scrollUntilVisible(
      find.byKey(ValueKey('home-group-${shown.last.summary.id}')),
      200,
      scrollable: find
          .descendant(
            of: find.byKey(const Key('home-list')),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    expect(find.text(shown.last.summary.name), findsOneWidget);
  });
}
