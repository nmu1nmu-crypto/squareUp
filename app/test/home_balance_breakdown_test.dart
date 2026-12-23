import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:squared/src/widgets/balance_breakdown.dart';
import 'package:squared/src/widgets/settle_sheet.dart';

import 'free_features_test.dart' show start;

/// Set SCREENSHOTS=dir to save PNGs of the window in light and dark.
final _shots = Platform.environment['SCREENSHOTS'];

Future<void> _readFonts() async {
  final root =
      '${Platform.environment['FLUTTER_ROOT']}'
      '/bin/cache/artifacts/material_fonts';
  final roboto = FontLoader('Roboto');
  for (final w in ['Regular', 'Medium', 'Bold', 'Black']) {
    roboto.addFont(
      File('$root/Roboto-$w.ttf').readAsBytes().then(ByteData.sublistView),
    );
  }
  await roboto.load();
  final icons = FontLoader('MaterialIcons')
    ..addFont(
      File('$root/MaterialIcons-Regular.otf')
          .readAsBytes()
          .then(ByteData.sublistView),
    );
  await icons.load();
}

Future<void> _shot(WidgetTester tester, String name) async {
  if (_shots == null) return;
  await tester.runAsync(() async {
    final layer = tester.binding.renderViews.first.debugLayer! as OffsetLayer;
    final image = await layer.toImage(Offset.zero & tester.view.physicalSize);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    await File('$_shots/$name.png').writeAsBytes(bytes!.buffer.asUint8List());
  });
}

/// Home: tapping "You are owed" or "You owe" opens a window with a table of
/// each person, their group and the amount, closed with the X.
void main() {
  setUpAll(() async {
    if (_shots != null) await _readFonts();
  });

  for (final mode in ['light', 'dark']) {
    testWidgets('balance cards open who owes what ($mode)', (tester) async {
      SharedPreferences.setMockInitialValues({});
      if (mode == 'dark') {
        tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
        addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
      }
      await start(tester);
      await _shot(tester, 'home-$mode');
      final screen = tester.view.physicalSize / tester.view.devicePixelRatio;

      await tester.tap(find.text('You are owed'));
      await tester.pumpAndSettle();
      final owed = find.byKey(const Key('breakdown-owed'));
      expect(owed, findsOneWidget);
      expect(find.byKey(const Key('breakdown-table')), findsOneWidget);
      expect(
        find.descendant(of: owed, matching: find.text('Who owes you')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: owed, matching: find.text('Group')),
        findsOneWidget,
      );
      // No bigger than 80% of the screen.
      final box = tester.getSize(
        find.descendant(of: owed, matching: find.byType(Material)).first,
      );
      expect(box.width, lessThanOrEqualTo(screen.width * 0.8 + 0.5));
      expect(box.height, lessThanOrEqualTo(screen.height * 0.8 + 0.5));
      await _shot(tester, 'owed-$mode');

      await tester.tap(find.byKey(const Key('breakdown-close')));
      await tester.pumpAndSettle();
      expect(owed, findsNothing);

      await tester.tap(find.text('You owe').first);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('breakdown-owe')), findsOneWidget);
      await _shot(tester, 'owe-$mode');
      await tester.tap(find.byKey(const Key('breakdown-close')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('breakdown-owe')), findsNothing);
    });
  }

  for (final (card, window, column) in [
    ('You are owed', 'breakdown-owed', 0),
    ('You owe', 'breakdown-owe', 1),
    ('You owe', 'breakdown-owe', 2),
  ]) {
    testWidgets('tapping column $column of a $card row opens settle up', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({});
      await start(tester);
      await tester.tap(find.text(card).first);
      await tester.pumpAndSettle();
      final window0 = find.byKey(Key(window));
      final payment = tester
          .widget<BalanceBreakdown>(find.byType(BalanceBreakdown))
          .rows
          .first;

      // The very edge of the cell counts too, not just the words.
      final cell = tester.getRect(
        find
            .descendant(of: window0, matching: find.byType(TableRowInkWell))
            .at(column),
      );
      await tester.tapAt(cell.topLeft + const Offset(3, 3));
      await tester.pumpAndSettle();

      expect(window0, findsNothing);
      final sheet = tester.widget<SettleSheet>(find.byType(SettleSheet));
      expect(sheet.groupId, payment.group.summary.id);
      expect(sheet.from.id, payment.from.id);
      expect(sheet.to.id, payment.to.id);
      expect(sheet.amount, payment.amount);
      if (column == 0) await _shot(tester, 'settle-sheet');
    });
  }

  testWidgets('the arrow badge lines up with the amount', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await start(tester);
    final card = find.byKey(const Key('total-card')).first;
    Rect rect(Finder f) =>
        tester.getRect(find.descendant(of: card, matching: f).first);
    final amount = rect(find.byType(FittedBox));
    final badge = rect(find.byIcon(Icons.arrow_upward_rounded));
    final open = rect(find.byKey(const Key('total-card-open')));
    expect(badge.center.dy, closeTo(amount.center.dy, 1));
    expect(open.bottom, lessThan(amount.top));
    expect(open.right, closeTo(tester.getRect(card).right - 12, 1));
  });
}
