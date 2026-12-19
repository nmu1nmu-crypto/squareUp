import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:squared/src/app.dart';
import 'package:squared/src/auth/auth_service.dart';
import 'package:squared/src/data/demo_repository.dart';
import 'package:squared/src/data/local_prefs.dart';
import 'package:squared/src/data/models.dart';
import 'package:squared/src/screens/itemize_screen.dart';
import 'package:squared_core/squared_core.dart';

Future<DemoRepository> start(WidgetTester tester) async {
  tester.view.physicalSize = const Size(1170, 2532);
  tester.view.devicePixelRatio = 3;
  tester.platformDispatcher.localeTestValue = const Locale('en', 'GB');
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearLocaleTestValue);
  final repo = DemoRepository();
  await tester.pumpWidget(
    SquaredApp(auth: DemoAuthService()..enterDemo(), repository: repo),
  );
  await tester.pumpAndSettle();
  return repo;
}

/// Scrolls [finder] to the middle of the screen. The plain
/// `tester.ensureVisible` moves it to the very top, where the group page's
/// sticky bar sits over it.
Future<void> reveal(WidgetTester tester, Finder finder) async {
  Scrollable.ensureVisible(tester.element(finder), alignment: 0.5);
  await tester.pumpAndSettle();
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('itemize', () {
    const a = Member(id: 'a', name: 'A');
    const b = Member(id: 'b', name: 'B');
    const c = Member(id: 'c', name: 'C');

    test('shared and single items, tax in proportion', () {
      final r = itemize(
        members: [a, b, c],
        items: [
          (3000, {'a', 'b', 'c'}), // starter: 10 each
          (2000, {'a'}), // A's main
          (1000, {'b'}), // B's main
        ],
        extra: 600, // service: by subtotal 30/20/10
      );
      expect(r.total, 6600);
      expect(r.perPerson, {'a': 3300, 'b': 2200, 'c': 1100});
      expect(r.perPerson.values.reduce((x, y) => x + y), r.total);
    });

    test('odd pennies still add up', () {
      final r = itemize(
        members: [a, b, c],
        items: [
          (1000, {'a', 'b', 'c'}),
        ],
        extra: 1,
      );
      expect(r.perPerson.values.reduce((x, y) => x + y), 1001);
    });
  });

  testWidgets('groups page: overall balance, owes lines, filter', (
    tester,
  ) async {
    await start(tester);
    await tester.tap(find.text('Groups').last);
    await tester.pumpAndSettle();

    // +£124.67 owed, -£22 owe => overall owed £102.67.
    expect(
      find.text('Overall, you are owed £102.67', findRichText: true),
      findsOneWidget,
    );
    expect(
      find.text('You owe James £22.00', findRichText: true),
      findsOneWidget,
    );
    expect(
      find.text('Priya owes you £55.00', findRichText: true),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const Key('group-filter')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Groups you owe'));
    await tester.pumpAndSettle();
    expect(find.text('Golf Weekend'), findsOneWidget);
    expect(find.text('House Bills'), findsNothing);
    await tester.tap(find.text('Clear filter'));
    await tester.pumpAndSettle();
    expect(find.text('House Bills'), findsOneWidget);
    await tester.scrollUntilVisible(find.byKey(const Key('start-group')), 200);
    expect(find.byKey(const Key('start-group')), findsOneWidget);
  });

  testWidgets('search finds expenses by name and category', (tester) async {
    await start(tester);
    await tester.tap(find.text('Groups').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Search expenses'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('search-field')), 'boat');
    await tester.pumpAndSettle();
    expect(find.text('Boat trip'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('search-field')), 'sport');
    await tester.pumpAndSettle();
    expect(find.text('Green fees'), findsOneWidget);
  });

  testWidgets('spending charts total my share', (tester) async {
    await start(tester);
    await tester.tap(find.text('Activity'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Spending charts'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('spending-total')), findsOneWidget);
    expect(find.text('By category'), findsOneWidget);
    await tester.tap(find.text('All time'));
    await tester.pumpAndSettle();
    // My shares: taverna 24 + taxi 24 + boat €40 (=£33.33) + golf 22 +
    // electricity 55 + party food 30 = £188.33.
    expect(
      tester.widget<Text>(find.byKey(const Key('spending-total'))).data,
      '£188.33',
    );
  });

  testWidgets('profile: edit name', (tester) async {
    final repo = await start(tester);
    await tester.tap(find.text('Profile'));
    await tester.pumpAndSettle();
    expect(find.text('Everything is free'), findsNothing);
    await tester.tap(find.byKey(const Key('account-settings')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('edit-name')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('name-field')), 'Naeem');
    await tester.tap(find.byKey(const Key('save-name')));
    await tester.pumpAndSettle();
    expect((await repo.loadProfile()).name, 'Naeem');
    expect(find.text('Naeem'), findsWidgets);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.byKey(const Key('delete-account')),
      200,
    );
    expect(find.byKey(const Key('delete-account')), findsOneWidget);
  });

  testWidgets('a % split can be remembered for a group', (tester) async {
    await start(tester);
    await tester.tap(find.byKey(const Key('nav-add')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('amount')), '100');
    await tester.enterText(find.byKey(const Key('description')), 'Villa');
    await tester.tap(find.text('By %'));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ListView), const Offset(0, -300));
    await tester.pumpAndSettle();
    final fields = find.descendant(
      of: find.byType(ListView),
      matching: find.widgetWithText(TextFormField, '%'),
    );
    expect(fields, findsNWidgets(4));
    for (var i = 0; i < 4; i++) {
      await tester.enterText(fields.at(i), '25');
    }
    await tester.pumpAndSettle();
    await tester.dragUntilVisible(
      find.byKey(const Key('remember-split')),
      find.byType(ListView),
      const Offset(0, -200),
    );
    await tester.tap(find.byKey(const Key('remember-split')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('save')));
    await tester.pumpAndSettle();

    final saved = await LocalPrefs.defaultSplit('g-greece');
    expect(saved?.method, SplitMethod.percentage);
    expect(saved?.inputs.values.toSet(), {'25'});
  });
}
