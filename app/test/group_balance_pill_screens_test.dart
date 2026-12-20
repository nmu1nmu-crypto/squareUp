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
import 'package:squared_core/squared_core.dart';

/// Opens a group in each of the five balance pill stages on an iPhone,
/// light and dark, and fails on any layout error. Set SCREENSHOTS=dir to
/// also save a PNG of each group header.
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

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  for (final mode in [ThemeMode.light, ThemeMode.dark]) {
    testWidgets('balance pill stages ${mode.name}', (t) async {
      if (_shots != null) await t.runAsync(_fonts);
      t.view.physicalSize = const Size(393, 852) * 3;
      t.view.devicePixelRatio = 3;
      t.view.padding = const FakeViewPadding(top: 59 * 3, bottom: 34 * 3);
      t.platformDispatcher.localeTestValue = const Locale('en', 'GB');
      addTearDown(t.view.reset);
      final errors = <String>[];
      final old = FlutterError.onError;
      FlutterError.onError = (d) =>
          errors.add(d.exceptionAsString().split('\n').first);
      addTearDown(() => FlutterError.onError = old);

      final repo = DemoRepository();
      // I'm square, but James still owes Tom.
      final lads = await repo.createGroup(
        name: 'Lads Trip',
        kind: GroupKind.friends,
        currency: 'GBP',
      );
      await repo.addMember(lads, 'Tom');
      await repo.addMember(lads, 'James');
      final g = await repo.loadGroup(lads);
      String m(String name) => g.members.firstWhere((x) => x.name == name).id;
      final me = g.members.firstWhere((x) => x.isMe).id;
      await repo.addExpense(
        NewExpense(
          groupId: lads,
          description: 'Taxi',
          currency: 'GBP',
          amountMinor: 3000,
          method: SplitMethod.equal,
          categoryId: 'transport',
          paid: {m('Tom'): 3000},
          owed: {me: 1000, m('Tom'): 1000, m('James'): 1000},
        ),
      );
      await repo.recordPayment(
        groupId: lads,
        fromMemberId: me,
        toMemberId: m('Tom'),
        amount: Money(1000, 'GBP'),
      );
      // A group with a friend but no expenses yet. (With only me in it the
      // cover hides the pill altogether.)
      final fresh = await repo.createGroup(
        name: 'Lisbon 2027',
        kind: GroupKind.trip,
        currency: 'GBP',
      );
      await repo.addMember(fresh, 'Mia');
      final groups = await repo.loadAllGroups();
      String id(String name) =>
          groups.firstWhere((x) => x.summary.name == name).summary.id;

      await t.pumpWidget(
        SquaredApp(
          auth: DemoAuthService()..enterDemo(),
          repository: repo,
          appearance: Appearance(mode),
        ),
      );
      await t.pumpAndSettle();
      final router = GoRouter.of(t.element(find.byType(Scaffold).first));

      for (final (name, gid, key) in [
        ('1-owe', id('Golf Weekend'), 'balance-badge-owe'),
        ('2-owed', id('Greece Trip'), 'balance-badge-owed'),
        ('3-you-settled', lads, 'balance-badge-you-settled'),
        ('4-all-settled', id('Christmas Party'), 'balance-badge-settled'),
        ('5-no-expenses', fresh, 'balance-badge-empty'),
      ]) {
        router.go('/groups/$gid');
        await t.pumpAndSettle();
        expect(find.byKey(Key(key)), findsOneWidget, reason: name);
        await _shot(t, '${mode.name}-$name');
      }
      expect(errors, isEmpty);
    });
  }
}
