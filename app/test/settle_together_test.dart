import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:squared/src/app.dart';
import 'package:squared/src/appearance.dart';
import 'package:squared/src/auth/auth_service.dart';
import 'package:squared/src/data/demo_repository.dart';
import 'package:squared/src/data/models.dart';
import 'package:squared/src/data/repository.dart';
import 'package:squared_core/squared_core.dart';

/// Couples who settle as one. The screens test also saves pictures with
/// SCREENSHOTS=dir.
final _shots = Platform.environment['SCREENSHOTS'];

Future<void> _fonts() async {
  final root =
      '${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts';
  final r = FontLoader('Roboto');
  for (final w in ['Regular', 'Medium', 'Bold', 'Black']) {
    r.addFont(
      File('$root/Roboto-$w.ttf').readAsBytes().then(ByteData.sublistView),
    );
  }
  await r.load();
  await (FontLoader('MaterialIcons')..addFont(
        File('$root/MaterialIcons-Regular.otf')
            .readAsBytes()
            .then(ByteData.sublistView),
      ))
      .load();
}

Future<void> _shot(WidgetTester t, String name) async {
  if (_shots == null) return;
  await t.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 300)),
  );
  await t.pumpAndSettle();
  await t.runAsync(() async {
    final layer = t.binding.renderViews.first.debugLayer! as OffsetLayer;
    final img = await layer.toImage(Offset.zero & t.view.physicalSize);
    final b = await img.toByteData(format: ui.ImageByteFormat.png);
    await File('$_shots/$name.png').writeAsBytes(b!.buffer.asUint8List());
  });
}

/// Five people, equal splits of £500: Alex (me) paid £240, James £150 and
/// Jo £110. Sam and Jo are the couple: £100 owed and £10 due back.
Future<(DemoRepository, String, Map<String, String>)> _lakes() async {
  final repo = DemoRepository();
  final id = await repo.createGroup(
    name: 'Lake District',
    kind: GroupKind.trip,
    currency: 'GBP',
  );
  for (final n in ['James', 'Priya', 'Sam', 'Jo']) {
    await repo.addMember(id, n);
  }
  final g = await repo.loadGroup(id);
  final ids = {for (final m in g.members) m.isMe ? 'me' : m.name: m.id};
  for (final (what, who, minor) in [
    ('Cottage', 'me', 24000),
    ('Pub dinner', 'James', 15000),
    ('Groceries', 'Jo', 11000),
  ]) {
    await repo.addExpense(
      NewExpense(
        groupId: id,
        description: what,
        currency: 'GBP',
        amountMinor: minor,
        method: SplitMethod.equal,
        categoryId: 'general',
        paid: {ids[who]!: minor},
        owed: splitEqual(minor, ids.values.toList()),
      ),
    );
  }
  return (repo, id, ids);
}

Future<List<String>> _plan(DemoRepository repo, String id) async {
  final view = await repo.loadSettleView();
  return [
    for (final p in PendingPayment.inGroup(await repo.loadGroup(id), view))
      '${p.from.youName} ${p.from.owes} ${p.to.youName} ${p.amount.format()}',
  ];
}

Future<void> _record(DemoRepository repo, PendingPayment p) async {
  final view = await repo.loadSettleView();
  await repo.recordSettlement(
    payments: [
      for (final l in p.ledger)
        (
          groupId: p.group.summary.id,
          fromMemberId: l.from,
          toMemberId: l.to,
          amount: l.amount,
        ),
    ],
    notice: SettleNotice.build(
      from: p.from,
      to: p.to,
      paid: p.amount,
      legs: [p],
      view: view,
    ),
  );
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('a couple settle as one, and unlinking puts it back', () async {
    final (repo, id, ids) = await _lakes();
    const apart = [
      'Priya owes You £100.00',
      'Sam owes James £50.00',
      'Sam owes You £40.00',
      'Sam owes Jo £10.00',
    ];
    expect(await _plan(repo, id), unorderedEquals(apart));

    await repo.linkCouple(id, ids['Sam']!, ids['Jo']!);
    expect(
      await _plan(repo, id),
      unorderedEquals([
        'Priya owes You £100.00',
        'Sam & Jo owe James £50.00',
        'Sam & Jo owe You £40.00',
      ]),
    );
    // Shares and each person's own balance are untouched.
    final g = await repo.loadGroup(id);
    expect(g.balances['GBP'], {
      ids['me']: 14000,
      ids['James']: 5000,
      ids['Priya']: -10000,
      ids['Sam']: -10000,
      ids['Jo']: 1000,
    });
    // Nobody can be in two couples.
    await expectLater(
      repo.linkCouple(id, ids['Jo']!, ids['Priya']!),
      throwsStateError,
    );

    await repo.unlinkCouple(id, ids['Jo']!);
    expect(await _plan(repo, id), unorderedEquals(apart));
  });

  test('settling squares the group, though the two still differ', () async {
    final (repo, id, ids) = await _lakes();
    await repo.linkCouple(id, ids['Jo']!, ids['Sam']!);
    final view = await repo.loadSettleView();
    for (final p in PendingPayment.inGroup(await repo.loadGroup(id), view)) {
      // Saved under Sam, who is the one that owes.
      if (p.from.isCouple) expect(p.ledger.single.from, ids['Sam']);
      await _record(repo, p);
    }
    final g = await repo.loadGroup(id);
    expect(await _plan(repo, id), isEmpty);
    expect(g.isSettled, isTrue);
    expect(g.balances['GBP']![ids['Sam']], -1000);
    expect(g.balances['GBP']![ids['Jo']], 1000);

    // The difference between them shows once they are unlinked.
    await repo.unlinkCouple(id, ids['Sam']!);
    expect((await repo.loadGroup(id)).isSettled, isFalse);
    expect(await _plan(repo, id), ['Sam owes Jo £10.00']);
  });

  test('in a couple myself: joint balance, and payments are mine', () async {
    final (repo, id, ids) = await _lakes();
    await repo.linkCouple(id, ids['Priya']!, ids['me']!);
    final view = await repo.loadSettleView();
    final g = await repo.loadGroup(id);
    // £140 due to me, less Priya's £100.
    expect(view.myTotal(g.summary), Money(4000, 'GBP'));
    expect(g.summary.myBalances, [Money(4000, 'GBP')]);
    final mine = PendingPayment.mine([g], view);
    expect(mine.single.to.youName, 'You & Priya');
    expect(mine.single.ledger.single.to, ids['me']);
    final home = OverallBalance.fromPayments(mine, 'GBP').single;
    expect(home.owedToMe, Money(4000, 'GBP'));
    expect(home.iOwe.isZero, isTrue);
  });

  test('a couple square between them counts as settled', () async {
    final repo = DemoRepository();
    final id = await repo.createGroup(
      name: 'Two of three',
      kind: GroupKind.other,
      currency: 'GBP',
    );
    final a = await repo.addMember(id, 'Sam');
    final b = await repo.addMember(id, 'Jo');
    await repo.addExpense(
      NewExpense(
        groupId: id,
        description: 'Lunch',
        currency: 'GBP',
        amountMinor: 2000,
        method: SplitMethod.equal,
        categoryId: 'food',
        paid: {a: 2000},
        owed: {a: 1000, b: 1000},
      ),
    );
    expect((await repo.loadGroup(id)).summary.allSquare, isFalse);
    await repo.linkCouple(id, a, b);
    expect((await repo.loadGroup(id)).summary.allSquare, isTrue);
  });

  test('across groups, a couple only nets with the same couple', () async {
    final repo = DemoRepository();
    Future<(List<CombinedPayment>, List<PendingPayment>)> combine() async =>
        CombinedPayment.combine(
          PendingPayment.mine(
            await repo.loadAllGroups(),
            await repo.loadSettleView(),
          ),
        );
    // Apart, James is netted across Greece Trip and Golf Weekend.
    expect((await combine()).$1.single.other.name, 'James');

    // Linked in one group only: nothing to net with him alone.
    await repo.linkCouple('g-golf', 'james2', 'tom2');
    expect((await combine()).$1, isEmpty);

    // Linked in both (in either order), the couple is netted.
    await repo.linkCouple('g-greece', 'tom1', 'james1');
    final (both, rest) = await combine();
    expect(both.single.other.isCouple, isTrue);
    expect(both.single.legs.length, 2);
    expect(rest.where((p) => p.from.isCouple || p.to.isCouple), isEmpty);
  });

  test('both halves of a couple are told, and named', () async {
    final repo = DemoRepository();
    await repo.linkCouple('g-golf', 'james2', 'tom2');
    final view = await repo.loadSettleView();
    final p = PendingPayment.mine([
      await repo.loadGroup('g-golf'),
    ], view).single;
    final n = SettleNotice.build(
      from: p.from,
      to: p.to,
      paid: p.amount,
      legs: [p],
      view: view,
    );
    expect(n.notify(me: 'me'), {'james', 'tom'});
    expect((n.toJson()['to']! as Map)['people'], [
      {'name': 'James', 'user_id': 'james'},
      {'name': 'Tom', 'user_id': 'tom'},
    ]);
    expect(
      n.legs.single.how.last,
      startsWith('James & Tom settle together → are owed'),
    );
  });

  for (final mode in [ThemeMode.light, ThemeMode.dark]) {
    testWidgets('link, settle and unlink on screen, ${mode.name}', (t) async {
      if (_shots != null) await t.runAsync(_fonts);
      t.view.physicalSize = const Size(393, 852) * 3;
      t.view.devicePixelRatio = 3;
      t.view.padding = const FakeViewPadding(top: 59 * 3, bottom: 34 * 3);
      t.platformDispatcher.localeTestValue = const Locale('en', 'GB');
      addTearDown(t.view.reset);
      addTearDown(t.platformDispatcher.clearLocaleTestValue);
      final (repo, id, ids) = await _lakes();
      await t.pumpWidget(
        SquaredApp(
          auth: DemoAuthService()..enterDemo(),
          repository: repo,
          appearance: Appearance(mode),
        ),
      );
      await t.pumpAndSettle();
      Future<void> go(String path) async {
        GoRouter.of(t.element(find.byType(Scaffold).first)).go(path);
        await t.pumpAndSettle();
      }

      Future<void> tap(Finder f) async {
        await t.ensureVisible(f);
        await t.pumpAndSettle();
        await t.tap(f);
        await t.pumpAndSettle();
      }

      final m = mode.name;
      await go('/groups/$id');
      await t.tap(find.byKey(const Key('add-member')));
      await t.pumpAndSettle();
      await t.ensureVisible(find.byKey(const Key('settle-together')));
      await t.pumpAndSettle();
      await _shot(t, '$m-1-people');
      await tap(find.byKey(const Key('settle-together')));
      expect(
        t.widget<FilledButton>(find.byKey(const Key('couple-link'))).onPressed,
        isNull,
      );
      await tap(find.byKey(Key('couple-pick-${ids['Sam']}')));
      await tap(find.byKey(Key('couple-pick-${ids['Jo']}')));
      await _shot(t, '$m-2-pick');
      await tap(find.text('Settle Sam & Jo together'));
      expect(find.text('Sam & Jo now settle together'), findsOneWidget);
      await t.pump(const Duration(seconds: 6));
      await t.pumpAndSettle();

      await t.tap(find.byKey(const Key('add-member')));
      await t.pumpAndSettle();
      await t.ensureVisible(find.byKey(Key('unlink-${ids['Sam']}')));
      await t.pumpAndSettle();
      await _shot(t, '$m-3-linked');
      Navigator.of(t.element(find.byKey(Key('unlink-${ids['Sam']}')))).pop();
      await t.pumpAndSettle();

      await t.tap(find.byKey(const Key('chip-settle')));
      await t.pumpAndSettle();
      await _shot(t, '$m-4-group');
      expect(find.text('Sam & Jo owe James'), findsOneWidget);

      await go('/');
      await _shot(t, '$m-5-home');
      await go('/settle');
      await _shot(t, '$m-6-settle-up');
      final row = find.ancestor(
        of: find.text('Sam & Jo owe You'),
        matching: find.byType(Row),
      );
      await tap(
        find.descendant(of: row.first, matching: find.text('Settle up')),
      );
      expect(
        find.text('Sam −£100.00, Jo +£10.00 in this group'),
        findsOneWidget,
      );
      await _shot(t, '$m-7-sheet');
      await tap(find.byKey(const Key('settle-mark-received')));
      await tap(find.byKey(const Key('record-submit')));
      expect(find.text('Sam & Jo owe You'), findsNothing);
      expect(
        await _plan(repo, id),
        unorderedEquals([
          'Priya owes You £100.00',
          'Sam & Jo owe James £50.00',
        ]),
      );
      await t.pump(const Duration(seconds: 6));
      await t.pumpAndSettle();

      // Leave the group first: the page is still scrolled to Settle up.
      await go('/groups');
      await go('/groups/$id');
      await t.tap(find.byKey(const Key('add-member')));
      await t.pumpAndSettle();
      await tap(find.byKey(Key('unlink-${ids['Sam']}')));
      await tap(find.byKey(const Key('unlink-confirm')));
      expect((await repo.loadGroup(id)).summary.couples, isEmpty);
    });
  }

  testWidgets('paying a couple: pick who, and it is saved to them', (t) async {
    t.view.physicalSize = const Size(393, 852) * 3;
    t.view.devicePixelRatio = 3;
    t.platformDispatcher.localeTestValue = const Locale('en', 'GB');
    addTearDown(t.view.reset);
    addTearDown(t.platformDispatcher.clearLocaleTestValue);
    if (_shots != null) await t.runAsync(_fonts);
    final repo = DemoRepository();
    await repo.linkCouple('g-golf', 'james2', 'tom2');
    await t.pumpWidget(
      SquaredApp(auth: DemoAuthService()..enterDemo(), repository: repo),
    );
    await t.pumpAndSettle();
    GoRouter.of(t.element(find.byType(Scaffold).first)).go('/settle');
    await t.pumpAndSettle();
    final row = find.ancestor(
      of: find.text('You owe James & Tom'),
      matching: find.byType(Row),
    );
    await t.tap(
      find.descendant(of: row.first, matching: find.text('Settle up')),
    );
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('payee-tom2')));
    await t.pumpAndSettle();
    await _shot(t, 'light-8-pay-a-couple');
    await t.tap(find.byKey(const Key('settle-other-way')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('record-submit')));
    await t.pumpAndSettle();
    final g = await repo.loadGroup('g-golf');
    expect(g.payments.single.to.id, 'tom2');
    expect(g.payments.single.amount, Money(2200, 'GBP'));
  });
}
