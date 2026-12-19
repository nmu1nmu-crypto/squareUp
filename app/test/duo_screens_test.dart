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

/// Opens the main pages at each iPhone Duo screen size, light and dark,
/// and fails on any layout error (such as text running off a card).
/// Set SCREENSHOTS=dir to also save a PNG of each page.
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
  await t.runAsync(() async {
    final layer = t.binding.renderViews.first.debugLayer! as OffsetLayer;
    final img = await layer.toImage(Offset.zero & t.view.physicalSize);
    final b = await img.toByteData(format: ui.ImageByteFormat.png);
    await File('$_shots/$name.png').writeAsBytes(b!.buffer.asUint8List());
  });
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  const sizes = {
    'outer': Size(466, 678),
    'inner': Size(626, 890),
    'land': Size(890, 626),
  };
  for (final e in sizes.entries) {
    for (final mode in [ThemeMode.light, ThemeMode.dark]) {
      testWidgets('${e.key} ${mode.name}', (t) async {
        if (_shots != null) await t.runAsync(_fonts);
        t.view.physicalSize = e.value * 3;
        t.view.devicePixelRatio = 3;
        t.view.padding = const FakeViewPadding(top: 50 * 3, bottom: 20 * 3);
        t.platformDispatcher.localeTestValue = const Locale('en', 'GB');
        addTearDown(t.view.reset);
        final errors = <String>[];
        final old = FlutterError.onError;
        FlutterError.onError = (d) =>
            errors.add(d.exceptionAsString().split('\n').first);
        addTearDown(() => FlutterError.onError = old);
        await t.pumpWidget(
          SquaredApp(
            auth: DemoAuthService()..enterDemo(),
            repository: DemoRepository(),
            appearance: Appearance(mode),
          ),
        );
        await t.pumpAndSettle();
        final router = GoRouter.of(t.element(find.byType(Scaffold).first));
        for (final p in [
          '/',
          '/groups',
          '/groups/g-greece',
          '/activity',
          '/profile',
          '/settle',
          '/add?group=g-greece',
        ]) {
          if (p.startsWith('/add')) {
            router.push(p);
          } else {
            router.go(p);
          }
          await t.pumpAndSettle();
          await _shot(
            t,
            '${e.key}-${mode.name}-${p.replaceAll(RegExp(r'[/?=]'), '_')}',
          );
        }
        expect(errors, isEmpty);
      });
    }
  }
}
