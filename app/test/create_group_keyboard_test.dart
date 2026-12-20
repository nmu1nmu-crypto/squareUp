import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:squared/src/app.dart';
import 'package:squared/src/auth/auth_service.dart';
import 'package:squared/src/data/demo_repository.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('Create group: the tick in the top bar works with the keyboard '
      'up, and only trips offer dates', (tester) async {
    tester.view.physicalSize = const Size(1179, 2556);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    final repo = DemoRepository();
    final auth = DemoAuthService()..enterDemo();
    await tester.pumpWidget(SquaredApp(auth: auth, repository: repo));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Groups').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('new-group')));
    await tester.pumpAndSettle();

    tester.view.viewInsets = const FakeViewPadding(bottom: 1000);
    await tester.pumpAndSettle();
    final create = find.byKey(const Key('create-group'));
    expect(create, findsOneWidget);
    expect(tester.widget<IconButton>(create).onPressed, isNull);

    // Typing a name turns the tick on, no Enter needed.
    await tester.enterText(find.byKey(const Key('group-name')), 'Lisbon');
    await tester.pumpAndSettle();
    expect(tester.widget<IconButton>(create).onPressed, isNotNull);

    // Trip dates only for trips.
    tester.view.resetViewInsets();
    await tester.pumpAndSettle();
    expect(find.text('Add trip dates'), findsOneWidget);
    await tester.tap(find.byKey(const Key('type-home')));
    await tester.pumpAndSettle();
    expect(find.text('Add trip dates'), findsNothing);
    await tester.tap(find.byKey(const Key('type-trip')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('group-has-dates')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('trip-start')), findsOneWidget);
    expect(find.byKey(const Key('trip-end')), findsOneWidget);

    await tester.tap(create);
    await tester.pumpAndSettle();
    final made = (await repo.loadGroups()).firstWhere(
      (g) => g.name == 'Lisbon',
    );
    expect(made.startDate, isNotNull);
    expect(made.endDate, isNull);
  });
}
