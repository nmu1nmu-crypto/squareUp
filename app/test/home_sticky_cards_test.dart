import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'free_features_test.dart' show start;

/// On Home the greeting scrolls away, the two balance cards stay pinned
/// under the logo, and Settle up stays fixed just above the tab bar.
/// Set SCREENSHOTS=dir to save PNGs of Home at the top and scrolled.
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
  await tester.runAsync(() async {
    final layer = tester.binding.renderViews.first.debugLayer! as OffsetLayer;
    final image = await layer.toImage(Offset.zero & tester.view.physicalSize);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    await File('$_shots/$name.png').writeAsBytes(bytes!.buffer.asUint8List());
  });
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('balance cards pin under the logo, settle up stays at the foot', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390 * 3, 640 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await start(tester);

    final header = find.byKey(const Key('home-sticky-header'));
    final cards = find.byKey(const Key('home-balance-cards'));
    final footer = find.byKey(const Key('home-settle-footer'));
    expect(cards, findsOneWidget);
    expect(footer, findsOneWidget);
    final footerBefore = tester.getRect(footer);

    await tester.drag(
      find.byKey(const Key('home-list')),
      const Offset(0, -600),
    );
    await tester.pumpAndSettle();

    // Greeting went off the top; cards sit right under the logo bar.
    expect(find.textContaining('Good ').hitTestable(), findsNothing);
    expect(tester.getRect(cards).top, tester.getRect(header).bottom);
    expect(cards.hitTestable(), findsOneWidget);
    // Footer didn't move and stays tappable.
    expect(tester.getRect(footer), footerBefore);
    expect(find.text('Settle up made easy!').hitTestable(), findsOneWidget);
  });

  testWidgets('screenshots', skip: _shots == null, (tester) async {
    await tester.runAsync(_readFonts);
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
    await start(tester);
    await tester.runAsync(() => Future.delayed(const Duration(seconds: 1)));
    await tester.pumpAndSettle();
    await _shot(tester, 'home-top');
    await tester.drag(
      find.byKey(const Key('home-list')),
      const Offset(0, -600),
    );
    await tester.pumpAndSettle();
    await _shot(tester, 'home-scrolled');
  });
}
