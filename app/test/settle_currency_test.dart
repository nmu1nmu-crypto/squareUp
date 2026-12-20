import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:squared/src/app.dart';
import 'package:squared/src/auth/auth_service.dart';
import 'package:squared/src/data/demo_repository.dart';

Future<DemoRepository> startDemo(WidgetTester tester, Locale locale) async {
  tester.view.physicalSize = const Size(1170, 2532);
  tester.view.devicePixelRatio = 3;
  tester.platformDispatcher.localeTestValue = locale;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearLocaleTestValue);
  final repo = DemoRepository();
  await tester.pumpWidget(
    SquaredApp(auth: DemoAuthService(), repository: repo),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.text('Try the demo'));
  await tester.pumpAndSettle();
  return repo;
}

/// The page's main up-down scroll view (the group screen also has sideways
/// rows of chips and buttons).
final _vertical = find
    .byWidgetPredicate(
      (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
    )
    .first;

void main() {
  // The "Swipe right to pin" tip is already used, so all Home cards fit.
  setUp(() => SharedPreferences.setMockInitialValues({'pin_used': true}));

  testWidgets('settle currency follows the phone\'s country', (tester) async {
    final repo = await startDemo(tester, const Locale('fr', 'FR'));
    expect((await repo.loadSettings()).settleCurrency, 'EUR');
    // House Bills: +£110 = +€132 at the demo rate.
    expect(find.text('+€132.00'), findsOneWidget);
  });

  testWidgets('choosing a settle currency in settings', (tester) async {
    final repo = await startDemo(tester, const Locale('en', 'GB'));
    await tester.tap(find.text('Profile'));
    await tester.pumpAndSettle();
    expect(find.textContaining('from your country'), findsOneWidget);

    await tester.ensureVisible(find.byKey(const Key('settle-currency')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('settle-currency')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('US dollar (USD)'));
    await tester.pumpAndSettle();

    final s = await repo.loadSettings();
    expect(s.settleCurrency, 'USD');
    expect(s.auto, isFalse);

    await tester.tap(find.text('Home'));
    await tester.pumpAndSettle();
    // Golf Weekend: -£22 = -$29.33, with the original pounds shown too.
    expect(find.text('-\$29.33'), findsWidgets);
    expect(find.text('incl. -£22.00'), findsOneWidget);
  });

  testWidgets('settle up in your own currency across currencies', (
    tester,
  ) async {
    await startDemo(tester, const Locale('en', 'GB'));
    await tester.tap(find.text('Greece Trip'));
    await tester.pumpAndSettle();
    // Pounds and euros are combined into one set of payments in pounds.
    expect(find.textContaining('€'), findsWidgets); // breakdown + expenses
    await tester.scrollUntilVisible(
      find.text('Settle up').last,
      200,
      scrollable: _vertical,
    );
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -400));
    await tester.pumpAndSettle();
    final rows = find.widgetWithText(FilledButton, 'Settle up');
    expect(rows, findsWidgets);
    expect(tester.widgetList(rows).length, lessThanOrEqualTo(3));
  });

  testWidgets('+ button opens the newest group', (tester) async {
    await startDemo(tester, const Locale('en', 'GB'));
    await tester.tap(find.byKey(const Key('nav-add')));
    await tester.pumpAndSettle();
    // Greece Trip is the most recently created demo group.
    expect(find.text('Greece Trip'), findsOneWidget);
    expect(find.text('All 4 members'), findsOneWidget);
  });
}
