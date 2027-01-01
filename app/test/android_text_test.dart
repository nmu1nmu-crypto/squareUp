import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:squared/src/android_text.dart';
import 'package:squared/src/app.dart';
import 'package:squared/src/auth/auth_service.dart';
import 'package:squared/src/data/demo_repository.dart';

void main() {
  Future<TextScaler> homeScaler(WidgetTester t, double phoneSetting) async {
    SharedPreferences.setMockInitialValues({});
    t.platformDispatcher.textScaleFactorTestValue = phoneSetting;
    addTearDown(t.platformDispatcher.clearAllTestValues);
    await t.pumpWidget(
      SquaredApp(
        auth: DemoAuthService()..enterDemo(),
        repository: DemoRepository(),
      ),
    );
    await t.pumpAndSettle();
    return MediaQuery.textScalerOf(t.element(find.text('Your Groups')));
  }

  testWidgets('Android text is 7% smaller', (t) async {
    final s = await homeScaler(t, 1);
    expect(s.scale(17), closeTo(15.81, 0.01));
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('the phone text-size setting still applies', (t) async {
    final s = await homeScaler(t, 1.3);
    expect(s.scale(17), closeTo(17 * 0.93 * 1.3, 0.01));
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('iPhone text is unchanged', (t) async {
    final s = await homeScaler(t, 1);
    expect(s.scale(17), 17);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  test('small labels are not shrunk below 11', () {
    const s = SmallerTextScaler(TextScaler.noScaling);
    expect(s.scale(11.5), 11);
    expect(s.scale(10), 10);
  });
}
