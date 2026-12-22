import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:squared/src/data/local_prefs.dart';
import 'package:squared/src/data/models.dart';
import 'package:squared/src/theme.dart';

import 'free_features_test.dart' show start;

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('settled groups are darker and swipe left to archive', (
    tester,
  ) async {
    final repo = await start(tester);
    await tester.tap(find.text('Groups').last);
    await tester.pumpAndSettle();

    // The settled group sits on the darker settled card.
    final party = find.text('Christmas Party');
    await tester.scrollUntilVisible(party, 200);
    final card = tester.widget<Card>(
      find.ancestor(of: party, matching: find.byType(Card)).first,
    );
    expect(card.color, SquaredPalette.light.settledCard);

    // Groups that still owe money only swipe right (to pin), not to archive.
    expect(
      tester
          .widget<Dismissible>(
            find
                .ancestor(
                  of: find.text('Golf Weekend'),
                  matching: find.byType(Dismissible),
                )
                .first,
          )
          .direction,
      DismissDirection.startToEnd,
    );

    await tester.drag(party, const Offset(-500, 0));
    await tester.pumpAndSettle();
    expect(find.text('Christmas Party'), findsNothing);
    expect(find.text('Christmas Party archived'), findsNothing);
    expect(
      (await repo.loadGroups()).firstWhere((g) => g.id == 'g-party').archived,
      isTrue,
    );

    // It shows under the Archived filter, and can be brought back.
    await tester.scrollUntilVisible(
      find.byKey(const Key('group-filter')),
      -200,
    );
    await tester.tap(find.byKey(const Key('group-filter')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Archived groups'));
    await tester.pumpAndSettle();
    expect(find.text('Christmas Party'), findsOneWidget);
    expect(find.text('Golf Weekend'), findsNothing);

    await tester.drag(find.text('Christmas Party'), const Offset(-500, 0));
    await tester.pumpAndSettle();
    expect(find.text('Christmas Party'), findsNothing);
    await tester.tap(find.text('Clear filter'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Christmas Party'), 200);
    expect(find.text('Christmas Party'), findsOneWidget);
  });

  testWidgets('a new group with no expenses can be archived too', (
    tester,
  ) async {
    final repo = await start(tester);
    await repo.createGroup(
      name: 'Ski Trip',
      kind: GroupKind.trip,
      currency: 'GBP',
    );
    await tester.tap(find.text('Groups').last);
    await tester.pumpAndSettle();
    await tester.drag(find.text('Ski Trip'), const Offset(-500, 0));
    await tester.pumpAndSettle();
    expect(find.text('Ski Trip'), findsNothing);
    final ski = (await repo.loadGroups()).firstWhere(
      (g) => g.name == 'Ski Trip',
    );
    expect(ski.archived, isTrue);
  });

  testWidgets('a group with no expenses can be archived from Home too', (
    tester,
  ) async {
    final repo = await start(tester);
    await repo.createGroup(
      name: 'Football',
      kind: GroupKind.sport,
      currency: 'GBP',
    );
    await tester.pumpAndSettle();
    final card = find.descendant(
      of: find.byKey(const Key('home-groups')),
      matching: find.text('Football'),
    );
    await tester.ensureVisible(card);
    await tester.pumpAndSettle();
    await tester.drag(card, const Offset(-500, 0));
    await tester.pumpAndSettle();
    expect(card, findsNothing);
    final football = (await repo.loadGroups()).firstWhere(
      (g) => g.name == 'Football',
    );
    expect(football.archived, isTrue);
  });

  testWidgets('dark theme can be chosen in Profile and is remembered', (
    tester,
  ) async {
    await start(tester);
    await tester.tap(find.text('Profile'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('appearance-dark')));
    await tester.tap(find.byKey(const Key('appearance-dark')));
    await tester.pumpAndSettle();

    final context = tester.element(find.text('Account settings'));
    expect(Theme.of(context).brightness, Brightness.dark);
    expect(context.sq.isDark, isTrue);
    expect(await LocalPrefs.themeMode(), ThemeMode.dark);

    await tester.tap(find.byKey(const Key('appearance-light')));
    await tester.pumpAndSettle();
    expect(
      Theme.of(tester.element(find.text('Account settings'))).brightness,
      Brightness.light,
    );
  });

  testWidgets('account settings: phone, language, blocklist', (tester) async {
    final repo = await start(tester);
    await tester.tap(find.text('Profile'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('account-settings')));
    await tester.pumpAndSettle();
    expect(find.text('Account settings'), findsOneWidget);

    // Phone needs a country code.
    await tester.tap(find.byKey(const Key('edit-phone')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('phone-field')), '07700');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.text('Start with + and your country code'), findsOneWidget);
    await tester.enterText(
      find.byKey(const Key('phone-field')),
      '+44 7700 900123',
    );
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect((await repo.loadProfile()).phone, '+447700900123');
    expect(find.text('+447700900123'), findsOneWidget);

    await tester.ensureVisible(find.byKey(const Key('language')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('language')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Español'));
    await tester.pumpAndSettle();
    expect((await repo.loadProfile()).language, 'es');

    // Block someone from a group, then unblock from the blocklist.
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Home'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Golf Weekend'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('member-james2')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('block-member')));
    await tester.pumpAndSettle();
    expect((await repo.loadBlocked()).single.name, 'James');

    await tester.tap(find.text('Profile'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('account-settings')));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.byKey(const Key('blocklist')), 200);
    await tester.ensureVisible(find.byKey(const Key('blocklist')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('blocklist')));
    await tester.pumpAndSettle();
    expect(find.text('James'), findsOneWidget);
    await tester.tap(find.byKey(const Key('unblock-james')));
    await tester.pumpAndSettle();
    expect(find.text("You haven't blocked anyone."), findsOneWidget);
  });
}
