import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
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
import 'package:squared/src/screens/home_screen.dart';

/// Home on common phone sizes: smaller phones get tighter spacing, so they
/// show about as many groups as the largest iPhone.
///
/// Set SCREENSHOTS=dir to save a PNG of the main tabs at each size, and
/// STORE_FONT_DIR=dir (Inter-400.ttf to Inter-900.ttf) for the iPhone text.
final _shots = Platform.environment['SCREENSHOTS'];
final _fontDir = Platform.environment['STORE_FONT_DIR'];

Future<void> _fonts() async {
  final root =
      '${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts';
  final roboto = [
    for (final w in ['Regular', 'Medium', 'Bold', 'Black'])
      '$root/Roboto-$w.ttf',
  ];
  final ios = _fontDir == null
      ? roboto
      : [for (var w = 400; w <= 900; w += 100) '$_fontDir/Inter-$w.ttf'];
  for (final (family, files) in [
    ('Roboto', roboto),
    ('MaterialIcons', ['$root/MaterialIcons-Regular.otf']),
    ('CupertinoSystemText', ios),
    ('CupertinoSystemDisplay', ios),
  ]) {
    final loader = FontLoader(family);
    for (final f in files) {
      loader.addFont(File(f).readAsBytes().then(ByteData.sublistView));
    }
    await loader.load();
  }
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

Future<void> _open(
  WidgetTester t,
  Size size,
  double top,
  double bottom, {
  double textScale = 1,
}) async {
  SharedPreferences.setMockInitialValues({'pin_used': true});
  // Real letter widths, as the test font is far wider than any phone's.
  await t.runAsync(_fonts);
  t.view.physicalSize = size * 3;
  t.view.devicePixelRatio = 3;
  t.view.padding = FakeViewPadding(top: top * 3, bottom: bottom * 3);
  t.view.viewPadding = t.view.padding;
  t.platformDispatcher.localeTestValue = const Locale('en', 'GB');
  t.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(t.view.reset);
  addTearDown(t.platformDispatcher.clearAllTestValues);
  await t.pumpWidget(
    SquaredApp(
      auth: DemoAuthService()..enterDemo(),
      repository: DemoRepository(),
      appearance: Appearance(ThemeMode.dark),
    ),
  );
  await t.pumpAndSettle();
}

/// How many group cards fit between "Your Groups" and the settle banner.
double _groupsInView(WidgetTester t) {
  final cards = find.byType(GroupCard);
  final first = t.getRect(cards.first).top;
  final step = t.getRect(cards.at(1)).top - first;
  final end = t.getRect(find.byKey(const Key('home-settle-footer'))).top;
  return (end - first) / step;
}

void main() {
  const phones = {
    // name: (platform, points, top inset, bottom inset)
    'iphone-17-pro-max': (TargetPlatform.iOS, Size(440, 956), 62.0, 34.0),
    'iphone-17': (TargetPlatform.iOS, Size(402, 874), 62.0, 34.0),
    'iphone-14': (TargetPlatform.iOS, Size(390, 844), 47.0, 34.0),
    'iphone-se': (TargetPlatform.iOS, Size(375, 667), 20.0, 0.0),
    'pixel': (TargetPlatform.android, Size(412, 915), 36.0, 24.0),
    'galaxy': (TargetPlatform.android, Size(360, 780), 32.0, 24.0),
  };
  for (final MapEntry(key: name, value: (platform, size, top, bottom))
      in phones.entries) {
    testWidgets('$name fits', (t) async {
      await _open(t, size, top, bottom);
      // The Pro Max shows about 3.5; before tightening, others showed 1.4-2.7.
      expect(_groupsInView(t), greaterThan(name == 'iphone-se' ? 2.4 : 3.2));
      // Tightened controls stay big enough to tap.
      final least = platform == TargetPlatform.iOS ? 44.0 : 48.0;
      for (final control in [
        find.byKey(const Key('nav-add')),
        find.byKey(const Key('notification-bell')),
        find.byType(TotalCard).first,
        find.byType(GroupCard).first,
        find.byKey(const Key('home-settle-footer')),
      ]) {
        expect(t.getSize(control).shortestSide, greaterThanOrEqualTo(least));
      }
      // Everyday text is the same size on every phone.
      expect(t.widget<Text>(find.text('Golf Weekend')).style?.fontSize, 17);
      await _shot(t, '$name-home');
      final router = GoRouter.of(t.element(find.byType(Scaffold).first));
      for (final (tab, path) in [
        ('groups', '/groups'),
        ('group', '/groups/g-greece'),
        ('activity', '/activity'),
        ('profile', '/profile'),
        ('settle', '/settle'),
      ]) {
        router.go(path);
        await t.pumpAndSettle();
        await _shot(t, '$name-$tab');
      }
      expect(t.takeException(), isNull);
    }, variant: TargetPlatformVariant.only(platform));
  }

  testWidgets('a small phone with large text has no overflow', (t) async {
    await _open(t, const Size(375, 667), 20, 0, textScale: 1.3);
    expect(t.takeException(), isNull);
    await _shot(t, 'large-text-home');
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));
}
