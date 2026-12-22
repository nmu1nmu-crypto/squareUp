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

/// Reporting a person, an expense or a group. Set SCREENSHOTS=dir to also
/// save PNGs of the sheets, light and dark.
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

class _Offline extends DemoRepository {
  @override
  Future<void> report(
    ReportTarget target,
    ReportReason reason, {
    String details = '',
  }) => throw Exception('offline');
}

/// Opens the Greece trip in the demo.
Future<void> _open(
  WidgetTester t,
  DemoRepository repo, {
  ThemeMode mode = ThemeMode.light,
}) async {
  t.view.physicalSize = const Size(393, 852) * 3;
  t.view.devicePixelRatio = 3;
  t.view.padding = const FakeViewPadding(top: 59 * 3, bottom: 34 * 3);
  t.platformDispatcher.localeTestValue = const Locale('en', 'GB');
  addTearDown(t.view.reset);
  addTearDown(t.platformDispatcher.clearLocaleTestValue);
  await t.pumpWidget(
    SquaredApp(
      auth: DemoAuthService()..enterDemo(),
      repository: repo,
      appearance: Appearance(mode),
    ),
  );
  await t.pumpAndSettle();
  final g = (await repo.loadGroups()).firstWhere(
    (g) => g.name.contains('Greece'),
  );
  GoRouter.of(t.element(find.byType(Scaffold).first)).go('/groups/${g.id}');
  await t.pumpAndSettle();
}

Future<void> _tap(WidgetTester t, Finder f) async {
  await t.ensureVisible(f);
  await t.pumpAndSettle();
  await t.tap(f);
  await t.pumpAndSettle();
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  for (final mode in [ThemeMode.light, ThemeMode.dark]) {
    testWidgets('report a person and block them (${mode.name})', (t) async {
      if (_shots != null) await t.runAsync(_fonts);
      final repo = DemoRepository();
      await _open(t, repo, mode: mode);
      await t.tap(find.byKey(const Key('member-tom1')));
      await t.pumpAndSettle();
      await _shot(t, '${mode.name}-1-person');

      await _tap(t, find.byKey(const Key('report-member')));
      final send = find.byKey(const Key('report-send'));
      expect(t.widget<FilledButton>(send).onPressed, isNull);

      await _tap(t, find.byKey(const Key('report-harassment')));
      await t.enterText(
        find.byKey(const Key('report-details')),
        ' Rude notes ',
      );
      await _tap(t, find.byKey(const Key('report-block')));
      await _shot(t, '${mode.name}-2-report');
      await _tap(t, send);

      final (target, reason, details) = repo.reports.single;
      expect(target.kind, ReportKind.person);
      expect(target.name, 'Tom');
      expect(reason, ReportReason.harassment);
      expect(details, 'Rude notes');
      expect((await repo.loadBlocked()).single.name, 'Tom');
      expect(find.text('Report sent, and Tom is blocked.'), findsOneWidget);
    });
  }

  testWidgets('report a group from its menu', (t) async {
    if (_shots != null) await t.runAsync(_fonts);
    final repo = DemoRepository();
    await _open(t, repo);
    await t.tap(find.byTooltip('More').first);
    await t.pumpAndSettle();
    await _shot(t, 'light-3-group-menu');
    await _tap(t, find.byKey(const Key('menu-report')));
    expect(find.byKey(const Key('report-block')), findsNothing);
    await _tap(t, find.byKey(const Key('report-spam')));
    await _tap(t, find.byKey(const Key('report-send')));
    expect(repo.reports.single.$1.kind, ReportKind.group);
  });

  testWidgets('expenses others added can be reported, mine can be deleted', (
    t,
  ) async {
    if (_shots != null) await t.runAsync(_fonts);
    final repo = DemoRepository();
    await _open(t, repo);
    final id = (await repo.loadGroups())
        .firstWhere((g) => g.name.contains('Greece'))
        .id;
    final expenses = (await repo.loadGroup(id)).expenses;
    final theirs = expenses.firstWhere((e) => !e.addedByMe);
    final mine = expenses.firstWhere((e) => e.addedByMe);

    Future<void> open(ExpenseItem e) async {
      await t.scrollUntilVisible(
        find.text(e.description),
        150,
        scrollable: find.byType(Scrollable).first,
      );
      Scrollable.ensureVisible(
        t.element(find.text(e.description).first),
        alignment: 0.5,
      );
      await t.pumpAndSettle();
      await t.tap(find.text(e.description).first);
      await t.pumpAndSettle();
    }

    await open(mine);
    expect(find.byKey(const Key('delete-expense')), findsOneWidget);
    expect(find.byKey(const Key('report-expense')), findsNothing);
    await t.tapAt(const Offset(5, 5));
    await t.pumpAndSettle();

    await open(theirs);
    await _shot(t, 'light-4-expense');
    await _tap(t, find.byKey(const Key('report-expense')));
    await _tap(t, find.byKey(const Key('report-scam')));
    await _tap(t, find.byKey(const Key('report-send')));
    expect(repo.reports.single.$1.id, theirs.id);
  });

  testWidgets('a report that fails keeps the text and offers email', (t) async {
    final repo = _Offline();
    await _open(t, repo);
    await t.tap(find.byTooltip('More').first);
    await t.pumpAndSettle();
    await _tap(t, find.byKey(const Key('menu-report')));
    await _tap(t, find.byKey(const Key('report-other')));
    await t.enterText(find.byKey(const Key('report-details')), 'Keep me');
    await _tap(t, find.byKey(const Key('report-send')));
    expect(find.byKey(const Key('report-failed')), findsOneWidget);
    expect(find.byKey(const Key('report-email')), findsOneWidget);
    expect(find.text('Keep me'), findsOneWidget);
  });
}
