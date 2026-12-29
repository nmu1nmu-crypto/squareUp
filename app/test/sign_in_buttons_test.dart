import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:squared/src/app_scope.dart';
import 'package:squared/src/appearance.dart';
import 'package:squared/src/auth/auth_service.dart';
import 'package:squared/src/auth/sign_in_screen.dart';
import 'package:squared/src/data/demo_repository.dart';
import 'package:squared/src/theme.dart';

/// A signed-out real (non-demo) sign-in, counting Apple attempts.
class _FakeAuth extends DemoAuthService {
  int appleSignIns = 0;
  @override
  bool get isDemo => false;
  @override
  Future<void> signInWithApple() async => appleSignIns++;
}

/// Set SCREENSHOTS=dir to save each screen as a picture.
final _shots = Platform.environment['SCREENSHOTS'];

Future<void> _shoot(WidgetTester tester, String name) async {
  if (_shots == null) return;
  await tester.runAsync(() async {
    final layer = tester.binding.renderViews.first.debugLayer! as OffsetLayer;
    final image = await layer.toImage(Offset.zero & tester.view.physicalSize);
    final png = await image.toByteData(format: ui.ImageByteFormat.png);
    File('$_shots/$name.png').writeAsBytesSync(png!.buffer.asUint8List());
  });
}

Future<_FakeAuth> _open(
  WidgetTester tester, {
  ThemeMode mode = ThemeMode.light,
}) async {
  tester.view.physicalSize = const Size(412 * 2, 915 * 2);
  tester.view.devicePixelRatio = 2;
  addTearDown(tester.view.reset);
  final auth = _FakeAuth();
  await tester.pumpWidget(
    AppScope(
      auth: auth,
      repository: DemoRepository(),
      appearance: Appearance(mode),
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: buildTheme(
          mode == ThemeMode.dark ? Brightness.dark : Brightness.light,
        ),
        home: const SignInScreen(),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return auth;
}

void main() {
  setUpAll(() async {
    if (_shots == null) return;
    final fonts =
        '${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts';
    for (final (family, files) in [
      (
        'Roboto',
        ['Roboto-Regular.ttf', 'Roboto-Medium.ttf', 'Roboto-Bold.ttf'],
      ),
      ('MaterialIcons', ['MaterialIcons-Regular.otf']),
    ]) {
      final loader = FontLoader(family);
      for (final f in files) {
        loader.addFont(
          File('$fonts/$f').readAsBytes().then(ByteData.sublistView),
        );
      }
      await loader.load();
    }
  });

  double top(WidgetTester tester, Finder f) => tester.getTopLeft(f).dy;
  final google = find.text('Continue with Google');
  final appleButton = find.text('Continue with Apple');
  final appleLink = find.byKey(const Key('apple-link'));
  final email = find.text('Email me a sign-in link');

  testWidgets('Android: Google, then email, then a small Apple link', (
    tester,
  ) async {
    final auth = await _open(tester);
    expect(appleButton, findsNothing);
    expect(top(tester, google), lessThan(top(tester, email)));
    expect(
      top(tester, email),
      lessThan(top(tester, find.byKey(const Key('toggle-password')))),
    );
    expect(
      top(tester, find.byKey(const Key('toggle-password'))),
      lessThan(top(tester, appleLink)),
    );
    await _shoot(tester, 'android-light');

    await tester.tap(appleLink);
    await tester.pump();
    expect(auth.appleSignIns, 1);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('Android, dark', (tester) async {
    await _open(tester, mode: ThemeMode.dark);
    expect(appleLink, findsOneWidget);
    await _shoot(tester, 'android-dark');
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('iPhone: Apple button first, no link', (tester) async {
    await _open(tester);
    expect(appleLink, findsNothing);
    expect(top(tester, appleButton), lessThan(top(tester, google)));
    expect(top(tester, google), lessThan(top(tester, email)));
    await _shoot(tester, 'iphone-light');
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));
}
