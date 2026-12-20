import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:squared/src/app.dart';
import 'package:squared/src/auth/auth_service.dart';
import 'package:squared/src/contacts/phone_contacts.dart';
import 'package:squared/src/data/demo_repository.dart';
import 'package:squared/src/data/models.dart';

/// An address book with the same name twice (common on real phones).
class Dups extends PhoneContacts {
  @override
  Future<ContactsAccess> access() async => ContactsAccess.granted;
  @override
  Future<List<PhoneContact>> load() async => const [
    PhoneContact(name: 'Zed Q', contact: '1'),
    PhoneContact(name: 'Zed Q', contact: '2'),
  ];
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  testWidgets('two phone contacts with the same name show once, and picking '
      'someone keeps the list working', (tester) async {
    PhoneContacts.instance = Dups();
    tester.view.physicalSize = const Size(1179, 2556);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final repo = DemoRepository();
    await repo.createGroup(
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
    await tester.scrollUntilVisible(
      find.byKey(const Key('contact-Zed Q')).first,
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.byKey(const Key('contact-Zed Q')), findsOneWidget);
    await tester.tap(find.byKey(const Key('contact-Zed Q')));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('People to add'), findsOneWidget);
  });
}
