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
import 'package:squared/src/data/settle_view.dart';
import 'package:squared_core/squared_core.dart';

/// Opens every screen shown in the App Store and Google Play listings, at
/// the store's phone sizes, and fails on any layout error.
///
/// To remake the store images, set SCREENSHOTS=dir to save a PNG of each, and
/// STORE_FONT_DIR=dir (Inter-400.ttf to Inter-900.ttf) for the iPhone text.
final _shots = Platform.environment['SCREENSHOTS'];
final _fontDir = Platform.environment['STORE_FONT_DIR'];

/// The demo groups, without the "example rates (demo)" note.
class _StoreRepository extends DemoRepository {
  @override
  Future<SettleView> loadSettleView() async => SettleView(
    currency: (await super.loadSettleView()).currency,
    rates: ExchangeRates(
      base: 'USD',
      perBase: {'GBP': 0.75, 'EUR': 0.9},
      asOf: DateTime.now(),
    ),
  );
}

Future<void> _load(String family, Iterable<String> files) async {
  final loader = FontLoader(family);
  for (final f in files) {
    loader.addFont(File(f).readAsBytes().then(ByteData.sublistView));
  }
  await loader.load();
}

Future<void> _fonts() async {
  final root =
      '${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts';
  final roboto = [
    for (final w in ['Regular', 'Medium', 'Bold', 'Black'])
      '$root/Roboto-$w.ttf',
  ];
  await _load('Roboto', roboto);
  await _load('MaterialIcons', ['$root/MaterialIcons-Regular.otf']);
  // Apple's own font can't be bundled; Inter is the closest open one.
  final ios = _fontDir == null
      ? roboto
      : [for (var w = 400; w <= 900; w += 100) '$_fontDir/Inter-$w.ttf'];
  for (final family in ['CupertinoSystemText', 'CupertinoSystemDisplay']) {
    await _load(family, ios);
  }
}

Future<void> _shot(WidgetTester t, String name) async {
  if (_shots == null) return;
  // Let cover photos finish decoding.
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
  const phones = {
    'iphone': (TargetPlatform.iOS, Size(440, 956), 62.0, 34.0),
    'android': (TargetPlatform.android, Size(412, 892), 36.0, 24.0),
  };
  for (final MapEntry(key: phone, value: (platform, size, top, bottom))
      in phones.entries) {
    testWidgets('$phone store screens', (t) async {
      // The swipe tip is only for people who have never pinned a group.
      SharedPreferences.setMockInitialValues({'pin_used': true});
      if (_shots != null) await t.runAsync(_fonts);
      t.view.physicalSize = size * 3;
      t.view.devicePixelRatio = 3;
      t.view.padding = FakeViewPadding(top: top * 3, bottom: bottom * 3);
      t.view.viewPadding = t.view.padding;
      t.platformDispatcher.localeTestValue = const Locale('en', 'GB');
      addTearDown(t.view.reset);
      addTearDown(t.platformDispatcher.clearAllTestValues);
      final errors = <String>[];
      final old = FlutterError.onError;
      FlutterError.onError = (d) =>
          errors.add(d.exceptionAsString().split('\n').first);
      addTearDown(() => FlutterError.onError = old);

      final appearance = Appearance(ThemeMode.light);
      await t.pumpWidget(
        SquaredApp(
          auth: DemoAuthService()..enterDemo(),
          repository: _StoreRepository(),
          appearance: appearance,
        ),
      );
      await t.pumpAndSettle();
      final router = GoRouter.of(t.element(find.byType(Scaffold).first));

      expect(find.textContaining('demo'), findsNothing);
      await _shot(t, '$phone-home');
      for (final (name, path) in [
        ('group', '/groups/g-greece'),
        ('settle', '/settle'),
        ('groups', '/groups'),
        ('activity', '/activity'),
        ('members', '/groups/g-greece/add-members'),
      ]) {
        router.go(path);
        await t.pumpAndSettle();
        await _shot(t, '$phone-$name');
      }
      router.go('/');
      await t.pumpAndSettle();
      for (final (name, path) in [
        ('spending', '/spending'),
        ('newgroup', '/new-group'),
        ('add', '/add?group=g-greece'),
      ]) {
        router.push(path);
        await t.pumpAndSettle();
        if (name == 'add') {
          await t.enterText(find.byKey(const Key('amount')), '84.00');
          await t.enterText(
            find.byKey(const Key('description')),
            'Seafood lunch',
          );
          FocusManager.instance.primaryFocus?.unfocus();
          await t.pumpAndSettle();
        }
        await _shot(t, '$phone-$name');
        router.pop();
        await t.pumpAndSettle();
      }
      expect(errors, isEmpty);
    }, variant: TargetPlatformVariant.only(platform));
  }
}
