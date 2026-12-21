import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:squared/src/app.dart';
import 'package:squared/src/auth/auth_service.dart';
import 'package:squared/src/contacts/phone_contacts.dart';
import 'package:squared/src/data/demo_repository.dart';
import 'package:squared/src/screens/add_members_screen.dart';
import 'package:squared/src/data/models.dart';

class FakeContacts extends PhoneContacts {
  FakeContacts(this.state);
  ContactsAccess state;
  int asked = 0;

  @override
  Future<ContactsAccess> access() async => state;

  @override
  Future<ContactsAccess> request() async {
    asked++;
    return state = ContactsAccess.granted;
  }

  @override
  Future<List<PhoneContact>> load() async => const [
    PhoneContact(name: 'Bella Rossi', contact: '+44 7700 900123'),
    PhoneContact(name: 'Omar Khan', contact: 'omar@example.com'),
    PhoneContact(name: 'Sam'), // already listed from my groups
  ];
}

Future<String> _openAddMembers(WidgetTester tester, DemoRepository repo) async {
  tester.view.physicalSize = const Size(1179, 2556);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  final id = await repo.createGroup(
    name: 'Lisbon',
    kind: GroupKind.trip,
    currency: 'GBP',
  );
  await tester.pumpWidget(
    SquaredApp(auth: DemoAuthService()..enterDemo(), repository: repo),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.text('Groups').last);
  await tester.pumpAndSettle();
  await tester.tap(find.text('Lisbon').first);
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const Key('only-you-add')));
  await tester.pumpAndSettle();
  return id;
}

/// Invites "send" straight away, unless [sent] is false (sheet closed).
class FakeInviteSender extends InviteSender {
  bool sent = true;
  final shared = <String>[];
  @override
  Future<bool> share(String text, String subject, Rect? origin) async {
    shared.add(text);
    return sent;
  }

  /// Apps that "open": a link starting with one of these opens.
  final apps = <String>[];
  final opened = <Uri>[];
  @override
  Future<bool> open(Uri uri) async {
    if (!apps.any((a) => uri.toString().startsWith(a))) return false;
    opened.add(uri);
    return true;
  }
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    InviteSender.instance = FakeInviteSender();
  });
  tearDown(() => PhoneContacts.instance = PhoneContacts());

  testWidgets('phone contacts are listed after my groups, searchable, and '
      'picked with their number', (tester) async {
    PhoneContacts.instance = FakeContacts(ContactsAccess.granted);
    final repo = DemoRepository();
    final id = await _openAddMembers(tester, repo);
    final list = find.byType(Scrollable).first;

    await tester.scrollUntilVisible(
      find.byKey(const Key('contact-Bella Rossi')),
      300,
      scrollable: list,
    );
    expect(find.text('From your contacts'), findsOneWidget);
    // Sam is already listed from my groups, so not again under contacts.
    expect(find.byKey(const Key('contact-Sam')), findsNothing);

    // Search covers contacts too.
    await tester.enterText(find.byKey(const Key('member-search')), 'oma');
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('contact-Omar Khan')), findsOneWidget);
    expect(find.byKey(const Key('contact-Bella Rossi')), findsNothing);
    await tester.tap(find.byKey(const Key('contact-Omar Khan')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('add-members-next')));
    await tester.pumpAndSettle();

    // Their email came along for the invite.
    expect(find.text('Email to omar@example.com'), findsOneWidget);
    await tester.tap(find.byKey(const Key('invite-share-Omar Khan')));
    await tester.pumpAndSettle();
    final g = await repo.loadGroup(id);
    expect(g.members.map((m) => m.name), contains('Omar Khan'));
  });

  testWidgets('contacts are only read after tapping Show my phone contacts', (
    tester,
  ) async {
    final fake = FakeContacts(ContactsAccess.notAsked);
    PhoneContacts.instance = fake;
    await _openAddMembers(tester, DemoRepository());
    final list = find.byType(Scrollable).first;
    await tester.scrollUntilVisible(
      find.byKey(const Key('contacts-allow')),
      300,
      scrollable: list,
    );
    expect(find.byKey(const Key('contact-Bella Rossi')), findsNothing);
    expect(fake.asked, 0);
    await tester.tap(find.byKey(const Key('contacts-allow')));
    await tester.pumpAndSettle();
    expect(fake.asked, 1);
    await tester.scrollUntilVisible(
      find.byKey(const Key('contact-Bella Rossi')),
      300,
      scrollable: list,
    );
    expect(find.byKey(const Key('contacts-allow')), findsNothing);
  });

  test('WhatsApp numbers are international', () {
    expect(whatsAppNumber('+44 7700 900123', 'US'), '447700900123');
    expect(whatsAppNumber('0044 7700 900123', null), '447700900123');
    expect(whatsAppNumber('07700 900123', 'GB'), '447700900123');
    expect(whatsAppNumber('(415) 555-0100', 'US'), '14155550100');
    expect(whatsAppNumber('07700 900123', 'XX'), isNull);
  });

  testWidgets('Share next to each person sends only their own link: '
      'WhatsApp straight to a number, the share sheet otherwise; each one '
      'drops off the list, then the group', (tester) async {
    PhoneContacts.instance = FakeContacts(ContactsAccess.denied);
    tester.platformDispatcher.localeTestValue = const Locale('en', 'GB');
    addTearDown(tester.platformDispatcher.clearLocaleTestValue);
    final sender = FakeInviteSender()..apps.add('whatsapp:');
    InviteSender.instance = sender;
    final repo = DemoRepository();
    final id = await _openAddMembers(tester, repo);
    for (final (name, phone) in [('Sabu', '07700 900123'), ('Kim', null)]) {
      await tester.tap(find.byKey(const Key('add-new-person')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('member-name')), name);
      if (phone != null) {
        await tester.enterText(find.byKey(const Key('member-contact')), phone);
      }
      await tester.pump();
      await tester.tap(find.byKey(const Key('member-add')));
      await tester.pumpAndSettle();
    }
    await tester.tap(find.byKey(const Key('add-members-next')));
    await tester.pumpAndSettle();
    // No footer button: a Share next to each name.
    expect(find.byKey(const Key('invites-send')), findsNothing);
    expect(find.byKey(const Key('invite-share-Sabu')), findsOneWidget);
    expect(find.byKey(const Key('invite-share-Kim')), findsOneWidget);

    // Sabu: WhatsApp opens straight to his number, with only his link.
    await tester.tap(find.byKey(const Key('invite-share-Sabu')));
    await tester.pumpAndSettle();
    final wa = sender.opened.single;
    expect(wa.scheme, 'whatsapp');
    expect(wa.queryParameters['phone'], '447700900123');
    expect(wa.queryParameters['text'], contains('Hi Sabu'));
    expect(
      RegExp('/join/').allMatches(wa.queryParameters['text']!),
      hasLength(1),
    );
    // Same page, Sabu gone, Kim next.
    expect(find.byKey(const Key('invitee-Sabu')), findsNothing);
    expect(find.byKey(const Key('invitee-Kim')), findsOneWidget);

    // Kim: the share sheet with just her link; then back to the group.
    await tester.tap(find.byKey(const Key('invite-share-Kim')));
    await tester.pumpAndSettle();
    expect(sender.shared.single, contains('Hi Kim'));
    expect(RegExp('/join/').allMatches(sender.shared.single), hasLength(1));
    expect(find.byKey(const Key('invitee-Kim')), findsNothing);
    expect(find.byKey(const Key('add-members-next')), findsNothing);
    final g = await repo.loadGroup(id);
    expect(g.members.map((m) => m.name), containsAll(['Sabu', 'Kim']));
  });

  testWidgets('closing the share sheet keeps the person on the list, and '
      'sharing again does not add them twice', (tester) async {
    PhoneContacts.instance = FakeContacts(ContactsAccess.denied);
    final sender = FakeInviteSender()..sent = false;
    InviteSender.instance = sender;
    final repo = DemoRepository();
    final id = await _openAddMembers(tester, repo);
    await tester.tap(find.byKey(const Key('add-new-person')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('member-name')), 'Dad');
    await tester.pump();
    await tester.tap(find.byKey(const Key('member-add')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('add-members-next')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('invite-share-Dad')));
    await tester.pumpAndSettle();
    expect(sender.shared, hasLength(1));
    expect(find.byKey(const Key('invitee-Dad')), findsOneWidget);

    sender.sent = true;
    await tester.tap(find.byKey(const Key('invite-share-Dad')));
    await tester.pumpAndSettle();
    expect(sender.shared, hasLength(2));
    expect(find.byKey(const Key('invitee-Dad')), findsNothing);
    final g = await repo.loadGroup(id);
    expect(g.members.where((m) => m.name == 'Dad'), hasLength(1));

    // The People sheet says the invite went.
    await tester.tap(find.byKey(const Key('add-member')));
    await tester.pumpAndSettle();
    expect(find.text('Invite sent · Not joined yet'), findsOneWidget);
    expect(find.text('Invite again'), findsOneWidget);
  });
}
