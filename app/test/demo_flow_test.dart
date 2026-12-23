import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:squared/src/app.dart';
import 'package:squared/src/auth/auth_service.dart';
import 'package:squared/src/data/demo_repository.dart';
import 'package:squared/src/screens/add_members_screen.dart';

/// The page's main up-down scroll view (the group screen also has sideways
/// rows of chips and buttons).
final _vertical = find
    .byWidgetPredicate(
      (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
    )
    .first;

/// Invites "send" straight away, unless [sent] is false (sheet closed).
class FakeInviteSender extends InviteSender {
  bool sent = true;
  final shared = <String>[];
  @override
  Future<bool> share(String text, String subject, Rect? origin) async {
    shared.add(text);
    return sent;
  }

  @override
  Future<bool> open(Uri uri) async => false;
}

void main() {
  // The "Swipe right to pin" tip is already used, so all Home cards fit.
  setUp(() {
    SharedPreferences.setMockInitialValues({'pin_used': true});
    InviteSender.instance = FakeInviteSender();
  });

  testWidgets('demo: sign in, see balances, settle up, add an expense', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    tester.platformDispatcher.localeTestValue = const Locale('en', 'GB');
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearLocaleTestValue);

    await tester.pumpWidget(
      SquaredApp(auth: DemoAuthService(), repository: DemoRepository()),
    );
    await tester.pumpAndSettle();

    // Sign-in screen in demo mode.
    expect(find.bySemanticsLabel('squareUp365'), findsOneWidget);
    await tester.tap(find.text('Try the demo'));
    await tester.pumpAndSettle();

    // Home: everything shown in pounds (the phone is set to the UK).
    // Greece: +£48 and -€40 (= -£33.33 at the demo rate) -> +£14.67.
    expect(find.text('Greece Trip'), findsOneWidget);
    expect(find.text('+£14.67'), findsOneWidget);
    expect(find.text('incl. -€40.00'), findsOneWidget);
    expect(find.text('-£22.00'), findsWidgets);
    expect(find.text('+£110.00'), findsOneWidget);
    // Totals cards: owed £124.67, owe £22.00.
    expect(find.text('£124.67'), findsOneWidget);
    expect(find.text('£22.00'), findsOneWidget);
    // Payments involving me across groups.
    await tester.scrollUntilVisible(find.text('Settle with Friends'), 200);
    expect(find.text('Settle with Friends'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('House Bills'), -200);

    // Group screen with settle-up suggestions.
    // Clear of the Settle with Friends footer.
    await tester.ensureVisible(find.text('House Bills'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('House Bills'));
    await tester.pumpAndSettle();
    // The Settle up chip on the cover jumps to the settle-up section.
    await tester.tap(find.byKey(const Key('chip-settle')));
    await tester.pumpAndSettle();
    expect(find.text('Priya owes You').hitTestable(), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Priya owes You'),
      200,
      scrollable: _vertical,
    );
    expect(find.text('Priya owes You'), findsOneWidget);
    expect(find.text('Sam owes You'), findsOneWidget);
    final settle = find.widgetWithText(FilledButton, 'Settle up').first;
    await tester.ensureVisible(settle);
    await tester.pumpAndSettle();
    await tester.tap(settle);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('settle-mark-received')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('record-submit')));
    await tester.pumpAndSettle();
    expect(find.text('Priya owes You'), findsNothing);
    await tester.scrollUntilVisible(
      find.text('Priya paid You'),
      -200,
      scrollable: find
          .descendant(
            of: find.byType(CustomScrollView),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    expect(find.text('Priya paid You'), findsOneWidget);
    // Let the "Recorded" snackbar go away.
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();

    // Add a £30 expense split equally three ways, with a note.
    await tester.tap(find.byKey(const Key('nav-add')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('amount')), '30');
    await tester.enterText(find.byKey(const Key('description')), 'Broadband');
    await tester.pumpAndSettle();
    expect(find.text('£10.00 each · 3 people'), findsOneWidget);
    await tester.dragUntilVisible(
      find.byKey(const Key('notes')),
      find.byType(ListView),
      const Offset(0, -300),
    );
    await tester.enterText(find.byKey(const Key('notes')), 'December bill');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('save')));
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(
      find.text('Broadband'),
      -200,
      scrollable: _vertical,
    );
    expect(find.text('Broadband'), findsOneWidget);
    await tester.tap(find.text('Broadband'));
    await tester.pumpAndSettle();
    expect(find.text('December bill'), findsOneWidget);
    expect(find.text('You lent '), findsOneWidget);
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Sam owes You'),
      200,
      scrollable: _vertical,
    );
    expect(find.text('Sam owes You'), findsOneWidget);

    // Add someone to the group (back at the top, clear of the sticky bar).
    await tester.scrollUntilVisible(
      find.byKey(const Key('add-member')),
      -300,
      scrollable: _vertical,
    );
    await tester.drag(_vertical, const Offset(0, 600));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('add-member')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('people-add-name')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('add-new-person')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('member-name')), 'Jo');
    await tester.pump();
    await tester.tap(find.byKey(const Key('member-add')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('add-members-next')));
    await tester.pumpAndSettle();
    expect(find.text('Send invite'), findsOneWidget);
    await tester.tap(find.byKey(const Key('invite-share-Jo')));
    await tester.pumpAndSettle();
    expect(find.text('J'), findsOneWidget); // Jo's avatar

    // Activity tab shows the new expense; Profile has the settle currency.
    await tester.tap(find.text('Activity'));
    await tester.pumpAndSettle();
    expect(find.text('Broadband'), findsOneWidget);
    await tester.tap(find.text('Profile'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('settle-currency')), findsOneWidget);
  });

  testWidgets('demo: create a group with a friend', (tester) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    final auth = DemoAuthService()..enterDemo();
    await tester.pumpWidget(
      SquaredApp(auth: auth, repository: DemoRepository()),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Groups').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('new-group')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('group-name')), 'Lisbon 2027');
    await tester.pump();
    // Trip is the default type, so trip dates are offered.
    expect(find.text('Add trip dates'), findsOneWidget);
    await tester.tap(find.byKey(const Key('create-group')));
    await tester.pumpAndSettle();

    // Just me so far: the group page offers to add people.
    expect(find.text('Lisbon 2027'), findsWidgets);
    expect(find.byKey(const Key('only-you-card')), findsOneWidget);
    await tester.tap(find.byKey(const Key('only-you-add')));
    await tester.pumpAndSettle();

    // People from other groups are listed; pick one and add someone new.
    expect(find.text('Recent'), findsOneWidget);
    await tester.tap(find.byKey(const Key('add-new-person')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('member-name')), 'Mia');
    await tester.enterText(
      find.byKey(const Key('member-contact')),
      'mia@example.com',
    );
    await tester.pump();
    await tester.tap(find.byKey(const Key('member-add')));
    await tester.pumpAndSettle();
    expect(find.text('People to add'), findsOneWidget);
    await tester.tap(find.byKey(const Key('add-members-next')));
    await tester.pumpAndSettle();
    expect(find.text('Email to mia@example.com'), findsOneWidget);
    await tester.tap(find.byKey(const Key('invite-share-Mia')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('only-you-card')), findsNothing);
    expect(find.text('M'), findsOneWidget); // Mia's avatar
    expect(find.byKey(const Key('balance-badge-empty')), findsOneWidget);
    expect(find.text('No expenses yet'), findsOneWidget);
  });
}
