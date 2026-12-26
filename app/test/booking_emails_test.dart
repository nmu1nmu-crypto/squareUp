import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:squared/src/app.dart';
import 'package:squared/src/auth/auth_service.dart';
import 'package:squared/src/data/demo_repository.dart';
import 'package:squared/src/data/models.dart';

import 'free_features_test.dart' show start;

/// Gmail's confirmation email often has only a link, no code.
class _LinkOnly extends DemoRepository {
  @override
  Future<BookingInbox> bookingInbox(
    String groupId, {
    bool renew = false,
  }) async => BookingInbox(
    address: 'x+abcdefghij@inbound.postmarkapp.com',
    gmailLink: 'https://mail-settings.google.com/mail/vf-x',
    gmailCodeAt: DateTime.now(),
  );
}

GoRouter router(WidgetTester tester) =>
    GoRouter.of(tester.element(find.byType(Scaffold).first));

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('group menu → forward booking emails: address, steps, change', (
    tester,
  ) async {
    final repo = await start(tester);
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String;
        }
        return null;
      },
    );

    // Only Padel groups offer it.
    await tester.tap(find.text('Greece Trip'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('More').first);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('menu-emails')), findsNothing);
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();

    final padel = await repo.createGroup(
      name: 'Sunday Padel',
      kind: GroupKind.padel,
      currency: 'GBP',
    );
    // A group with only me shows no menu yet.
    await repo.addMember(padel, 'Sam');
    router(tester).go('/groups/$padel');
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('More').first);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('menu-emails')));
    await tester.pumpAndSettle();

    expect(find.text('Forward booking emails'), findsOneWidget);
    expect(find.text('Works with Padelstars'), findsOneWidget);
    expect(find.text('info@squareup365.com'), findsOneWidget);
    final first = tester
        .widget<SelectableText>(find.byKey(const Key('booking-email-address')))
        .data!;
    expect(
      first,
      matches(RegExp(r'^demo\+[a-z0-9]{10}@inbound\.postmarkapp\.com$')),
    );
    expect(find.text('Forward them automatically from Gmail'), findsOneWidget);
    // Padelstars confirmations come from nettla.co, not padelstars.co.uk.
    expect(
      find.textContaining('from:no-reply@nettla.co', skipOffstage: false),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const Key('copy-booking-address')));
    await tester.pumpAndSettle();
    expect(copied, first);
    expect(find.text('Address copied'), findsOneWidget);
    // Let the snack bar go so it doesn't cover the button at the bottom.
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(
      find.byKey(const Key('change-booking-address')),
      200,
      scrollable: find.byType(Scrollable).last,
    );
    expect(find.text('Added'), findsOneWidget);
    await tester.drag(find.byType(Scrollable).last, const Offset(0, -600));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('change-booking-address')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('confirm-change-address')));
    await tester.pumpAndSettle();
    final second = (await repo.bookingInbox('g-greece')).address!;
    expect(second, isNot(first));
  });

  testWidgets('a Gmail confirmation with only a link still shows Confirm', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final repo = _LinkOnly();
    final padel = await repo.createGroup(
      name: 'Sunday Padel',
      kind: GroupKind.padel,
      currency: 'GBP',
    );
    // A group with only me shows no menu yet.
    await repo.addMember(padel, 'Sam');
    await tester.pumpWidget(
      SquaredApp(auth: DemoAuthService()..enterDemo(), repository: repo),
    );
    await tester.pumpAndSettle();
    router(tester).go('/groups/$padel');
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('More').first);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('menu-emails')));
    await tester.pumpAndSettle();
    expect(find.text('Gmail wants you to confirm'), findsOneWidget);
    expect(find.byKey(const Key('gmail-confirm-link')), findsOneWidget);
    expect(find.byKey(const Key('gmail-code')), findsNothing);
  });
}
