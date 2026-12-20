import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:squared/src/app.dart';
import 'package:squared/src/auth/auth_service.dart';
import 'package:squared/src/contacts/phone_contacts.dart';
import 'package:squared/src/data/demo_repository.dart';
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

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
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
}
