import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:squared/src/app.dart';
import 'package:squared/src/auth/auth_service.dart';
import 'package:squared/src/data/demo_repository.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('Create Group can be reached while the keyboard is up', (
    tester,
  ) async {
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

    // Keyboard up: the bottom bar is hidden behind it.
    tester.view.viewInsets = const FakeViewPadding(bottom: 1000);
    await tester.pumpAndSettle();
    final create = find.byKey(const Key('create-group'));
    final form = find.byType(Scrollable).first;
    await tester.drag(form, const Offset(0, -3000));
    await tester.pumpAndSettle();
    expect(create, findsNothing);
    await tester.drag(form, const Offset(0, 3000));
    await tester.pumpAndSettle();

    // Typing a name shows the button at the end of the form, no Enter needed.
    await tester.enterText(find.byKey(const Key('group-name')), 'Lisbon');
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(create, 200, scrollable: form);
    expect(create, findsOneWidget);
    expect(tester.widget<FilledButton>(create).onPressed, isNotNull);

    // Keyboard down: back in the bottom bar.
    tester.view.resetViewInsets();
    await tester.pumpAndSettle();
    expect(create, findsOneWidget);
    expect(tester.widget<FilledButton>(create).onPressed, isNotNull);
  });
}
