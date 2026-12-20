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

  @override
  Future<bool> open(Uri uri) async => false;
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
    expect(find.text('omar@example.com'), findsOneWidget);
    await tester.tap(find.byKey(const Key('invites-send')));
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

  testWidgets('closing the share sheet without sending stays on Send invite '
      'and sending again does not add them twice', (tester) async {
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

    await tester.tap(find.byKey(const Key('invites-send')));
    await tester.pumpAndSettle();
    // Sheet closed: still here, Dad is in the group, Send works again.
    expect(sender.shared, hasLength(1));
    expect(find.text('Send Invite'), findsOneWidget);
    expect(find.textContaining('Dad is in the group'), findsOneWidget);

    sender.sent = true;
    await tester.tap(find.byKey(const Key('invites-send')));
    await tester.pumpAndSettle();
    expect(sender.shared, hasLength(2));
    expect(find.byKey(const Key('invites-send')), findsNothing);
    final g = await repo.loadGroup(id);
    expect(g.members.where((m) => m.name == 'Dad'), hasLength(1));

    // The People sheet says the invite went.
    await tester.tap(find.byKey(const Key('add-member')));
    await tester.pumpAndSettle();
    expect(find.text('Invite sent · Not joined yet'), findsOneWidget);
    expect(find.text('Invite again'), findsOneWidget);
  });
}
