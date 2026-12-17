import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:squared/src/app.dart';
import 'package:squared/src/auth/auth_service.dart';
import 'package:squared/src/data/demo_repository.dart';

void main() {
  testWidgets('demo: sign in, see balances, settle up, add an expense', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      SquaredApp(auth: DemoAuthService(), repository: DemoRepository()),
    );
    await tester.pumpAndSettle();

    // Sign-in screen in demo mode.
    expect(find.bySemanticsLabel('squareUp'), findsOneWidget);
    await tester.tap(find.text('Try the demo'));
    await tester.pumpAndSettle();

    // Home: the plan's example balances.
    expect(find.text('Greece Trip'), findsOneWidget);
    expect(find.text('+£48.00'), findsOneWidget);
    expect(find.text('-£22.00'), findsWidgets);
    expect(find.text('+£110.00'), findsOneWidget);
    expect(find.text('-€40.00'), findsWidgets); // kept separate from pounds

    // Group screen with settle-up suggestions.
    await tester.tap(find.text('House Bills'));
    await tester.pumpAndSettle();
    expect(find.text('Priya pays You'), findsOneWidget);
    expect(find.text('Sam pays You'), findsOneWidget);
    await tester.tap(find.text('Mark as paid').first);
    await tester.pumpAndSettle();
    expect(find.text('Priya paid You'), findsOneWidget);
    expect(find.text('Priya pays You'), findsNothing);
    // Let the "Recorded" snackbar go away.
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();

    // Add a £30 expense split equally three ways.
    await tester.tap(find.text('Add expense'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('amount')), '30');
    await tester.enterText(find.byKey(const Key('description')), 'Broadband');
    await tester.pumpAndSettle();
    expect(find.text('£10.00'), findsNWidgets(3));
    await tester.ensureVisible(find.byKey(const Key('save')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('save')));
    await tester.pumpAndSettle();

    expect(find.text('Broadband'), findsOneWidget);
    expect(find.text('Sam pays You'), findsOneWidget);
  });
}
