import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:squared/src/app.dart';
import 'package:squared/src/appearance.dart';
import 'package:squared/src/auth/auth_service.dart';
import 'package:squared/src/contacts/phone_contacts.dart';
import 'package:squared/src/data/demo_repository.dart';
import 'package:squared/src/screens/add_members_screen.dart';

/// Walks the create group flow (create, "only one here", add members, add
/// someone, send invites) on an iPhone, light and dark, and fails on any
/// layout error. Set SCREENSHOTS=dir to also save a PNG of each step.
final _shots = Platform.environment['SCREENSHOTS'];

Future<void> _fonts() async {
  final root =
      '${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts';
  final r = FontLoader('Roboto');
  for (final w in ['Regular', 'Medium', 'Bold', 'Black']) {
    r.addFont(
      File('$root/Roboto-$w.ttf').readAsBytes().then(ByteData.sublistView),
    );
  }
  await r.load();
  await (FontLoader('MaterialIcons')..addFont(
        File('$root/MaterialIcons-Regular.otf')
            .readAsBytes()
            .then(ByteData.sublistView),
      ))
      .load();
}

Future<void> _shot(WidgetTester t, String name) async {
  if (_shots == null) return;
  // Let photos finish decoding first.
  await t.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 300)),
  );
  await t.pumpAndSettle();
  await t.runAsync(() async {
    final layer = t.binding.renderViews.first.debugLayer! as OffsetLayer;
    final img = await layer.toImage(Offset.zero & t.view.physicalSize);
    final b = await img.toByteData(format: ui.ImageByteFormat.png);
    await File('$_shots/$name.png').writeAsBytes(b!.buffer.asUint8List());
  });
}

class _Contacts extends PhoneContacts {
  @override
  Future<ContactsAccess> access() async => ContactsAccess.granted;

  @override
  Future<List<PhoneContact>> load() async => const [
    PhoneContact(name: 'Bella Rossi', contact: '+44 7700 900123'),
    PhoneContact(name: 'Omar Khan', contact: 'omar@example.com'),
    PhoneContact(name: 'Zoe Hart', contact: '+44 7700 900456'),
  ];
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
    InviteSender.instance = FakeInviteSender();
    SharedPreferences.setMockInitialValues({});
    PhoneContacts.instance = _Contacts();
  });
  tearDown(() => PhoneContacts.instance = PhoneContacts());
  for (final mode in [ThemeMode.light, ThemeMode.dark]) {
    testWidgets('create group flow ${mode.name}', (t) async {
      if (_shots != null) await t.runAsync(_fonts);
      t.view.physicalSize = const Size(393, 852) * 3;
      t.view.devicePixelRatio = 3;
      t.view.padding = const FakeViewPadding(top: 59 * 3, bottom: 34 * 3);
      t.platformDispatcher.localeTestValue = const Locale('en', 'GB');
      addTearDown(t.view.reset);
      final errors = <String>[];
      final old = FlutterError.onError;
      FlutterError.onError = (d) =>
          errors.add(d.exceptionAsString().split('\n').first);
      addTearDown(() => FlutterError.onError = old);

      await t.pumpWidget(
        SquaredApp(
          auth: DemoAuthService()..enterDemo(),
          repository: DemoRepository(),
          appearance: Appearance(mode),
        ),
      );
      await t.pumpAndSettle();
      await t.tap(find.text('Groups').last);
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('new-group')));
      await t.pumpAndSettle();
      await t.enterText(find.byKey(const Key('group-name')), 'Lisbon 2027');
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('group-has-dates')));
      await t.pumpAndSettle();
      await _shot(t, '${mode.name}-1-create');

      await t.tap(find.byKey(const Key('type-home')));
      await t.pumpAndSettle();
      await _shot(t, '${mode.name}-1b-create-home');
      await t.tap(find.byKey(const Key('type-trip')));
      await t.pumpAndSettle();

      await t.tap(find.byKey(const Key('create-group')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('only-you-card')), findsOneWidget);
      // Nothing to settle or manage yet.
      expect(find.byKey(const Key('chip-settle')), findsNothing);
      expect(find.text('All settled up'), findsNothing);
      // The menu stays, without the money items.
      await t.tap(find.byTooltip('More').first);
      await t.pumpAndSettle();
      expect(find.byKey(const Key('menu-invite')), findsOneWidget);
      expect(find.byKey(const Key('menu-settle')), findsNothing);
      expect(find.byKey(const Key('menu-balances')), findsNothing);
      expect(find.byKey(const Key('menu-spending')), findsNothing);
      await _shot(t, '${mode.name}-2b-new-group-menu');
      await t.tapAt(const Offset(5, 5));
      await t.pumpAndSettle();
      await _shot(t, '${mode.name}-2-only-you');

      await t.tap(find.byKey(const Key('only-you-add')));
      await t.pumpAndSettle();
      await _shot(t, '${mode.name}-3-add-members');
      await t.scrollUntilVisible(
        find.text('From your contacts'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await t.drag(find.byType(Scrollable).first, const Offset(0, -200));
      await t.pumpAndSettle();
      await _shot(t, '${mode.name}-3b-contacts');
      await t.drag(find.byType(Scrollable).first, const Offset(0, 3000));
      await t.pumpAndSettle();

      await t.tap(find.byKey(const Key('add-new-person')));
      await t.pumpAndSettle();
      await t.enterText(find.byKey(const Key('member-name')), 'Sue');
      await t.enterText(
        find.byKey(const Key('member-contact')),
        'sue@example.com',
      );
      await t.pumpAndSettle();
      await _shot(t, '${mode.name}-4-add-someone');
      await t.tap(find.byKey(const Key('member-add')));
      await t.pumpAndSettle();
      // Pick the first two people from other groups too.
      final known = find.byWidgetPredicate(
        (w) =>
            w.key is ValueKey<String> &&
            (w.key! as ValueKey<String>).value.startsWith('known-'),
      );
      await t.tap(known.at(0));
      await t.tap(known.at(1));
      await t.pumpAndSettle();
      await _shot(t, '${mode.name}-5-people-to-add');

      await t.tap(find.byKey(const Key('add-members-next')));
      await t.pumpAndSettle();
      await _shot(t, '${mode.name}-6-send-invites');
      expect(find.text('Send invites'), findsOneWidget);
      // Back to add more: nobody is added yet, so the picks stay.
      await t.tap(find.byKey(const Key('invites-back')));
      await t.pumpAndSettle();
      expect(find.text('People to add'), findsOneWidget);
      await t.tap(find.byKey(const Key('add-new-person')));
      await t.pumpAndSettle();
      await t.enterText(find.byKey(const Key('member-name')), 'Ana');
      await t.pump();
      await t.tap(find.byKey(const Key('member-add')));
      await t.pumpAndSettle();
      expect(find.text('Next'), findsOneWidget);
      await t.tap(find.byKey(const Key('add-members-next')));
      await t.pumpAndSettle();
      expect(find.text('Send invites'), findsOneWidget);
      expect(find.byKey(const Key('invitee-Ana')), findsOneWidget);
      await _shot(t, '${mode.name}-6b-send-invites-4');
      // Share each one in turn; after the last, back to the group.
      final share = find.byWidgetPredicate(
        (w) =>
            w.key is ValueKey<String> &&
            (w.key! as ValueKey<String>).value.startsWith('invite-share-'),
      );
      while (share.evaluate().isNotEmpty) {
        await t.tap(share.first);
        await t.pumpAndSettle();
      }
      expect(find.byKey(const Key('only-you-card')), findsNothing);
      expect(find.byKey(const Key('chip-settle')), findsOneWidget);
      await _shot(t, '${mode.name}-7-group');

      expect(errors, isEmpty);
    });
  }
}
