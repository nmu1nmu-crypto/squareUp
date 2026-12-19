import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:squared/src/app.dart';
import 'package:squared/src/auth/auth_service.dart';
import 'package:squared/src/data/demo_repository.dart';
import 'package:squared/src/data/expense_icons.dart';
import 'package:squared/src/data/group_guess.dart';
import 'package:squared/src/data/models.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('guessGroupType', () {
    GroupGuess? g(String name) => guessGroupType(name);

    test('sports', () {
      expect(g('Sunday 5-a-side'), GroupGuess(GroupKind.sport, Sport.football));
      expect(g('Tuesday Padel'), GroupGuess(GroupKind.padel, Sport.padel));
      expect(g('Ski 2027'), GroupGuess(GroupKind.sport, Sport.skiing));
      expect(g('Chamonix chalet'), GroupGuess(GroupKind.sport, Sport.skiing));
      expect(g('Softball league'), GroupGuess(GroupKind.sport, Sport.baseball));
      expect(g('Baseball'), GroupGuess(GroupKind.sport, Sport.baseball));
      expect(g('Golf weekend'), GroupGuess(GroupKind.sport, Sport.golf));
      expect(g('Run club'), GroupGuess(GroupKind.sport, Sport.running));
    });

    test('every other type', () {
      expect(g('Greece 2027')?.kind, GroupKind.trip);
      expect(g('Road trip')?.kind, GroupKind.trip);
      expect(g('Flat 4B bills')?.kind, GroupKind.home);
      expect(g("Tom's birthday")?.kind, GroupKind.friends);
      expect(g('Friday dinners')?.kind, GroupKind.couple);
      expect(g('Misc'), isNull);
    });

    test('the first word wins', () {
      expect(g('Padel then dinner')?.sport, Sport.padel);
      expect(g('Dinner after padel')?.kind, GroupKind.couple);
      // Not inside other words.
      expect(g('Skillshare'), isNull);
    });
  });

  test('every sport has a bundled cover and the right kind', () {
    for (final s in Sport.values) {
      expect(s.coverAsset, startsWith('assets/covers/'));
      expect(s.kind, s == Sport.padel ? GroupKind.padel : GroupKind.sport);
      expect(sportFromImagePath(stockCoverPath(s)), s);
    }
    expect(sportFromImagePath('g1/cover-1.jpg'), isNull);
  });

  test('sport expenses show the group sport icon', () {
    expect(
      expenseIcon('sport', 'Pitch hire', sport: Sport.baseball),
      Icons.sports_soccer_rounded, // the description says football pitch
    );
    expect(
      expenseIcon('sport', 'Kit', sport: Sport.baseball),
      Icons.sports_baseball_rounded,
    );
    expect(
      expenseIcon('food', 'Kit', sport: Sport.baseball),
      isNot(Icons.sports_baseball_rounded),
    );
  });

  testWidgets('name picks the sport, sports slide out, cover can change', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1170, 2532);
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

    // Padel has no type chip of its own any more.
    expect(find.byKey(const Key('type-padel')), findsNothing);
    expect(find.byKey(const Key('sport-chips')), findsNothing);

    await tester.enterText(
      find.byKey(const Key('group-name')),
      'Thursday footy',
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('type-guessed')), findsOneWidget);
    expect(find.byKey(const Key('sport-chips')), findsOneWidget);
    ChoiceChip chip(String key) =>
        tester.widget<ChoiceChip>(find.byKey(Key(key)));
    expect(chip('type-sport').selected, isTrue);
    expect(chip('sport-football').selected, isTrue);

    // Picking a sport by hand stops the name changing it.
    await tester.scrollUntilVisible(
      find.byKey(const Key('sport-baseball')),
      120,
      scrollable: find.descendant(
        of: find.byKey(const Key('sport-chips')),
        matching: find.byType(Scrollable),
      ),
    );
    await tester.ensureVisible(find.byKey(const Key('sport-baseball')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('sport-baseball')));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.byKey(const Key('group-name')),
      -200,
      scrollable: find
          .byWidgetPredicate(
            (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
          )
          .first,
    );
    await tester.enterText(
      find.byKey(const Key('group-name')),
      'Thursday tennis',
    );
    await tester.pumpAndSettle();
    expect(chip('sport-baseball').selected, isTrue);
    expect(find.byKey(const Key('type-guessed')), findsNothing);

    await tester.tap(find.byKey(const Key('create-group')));
    await tester.pumpAndSettle();
    expect(find.text('Thursday tennis'), findsWidgets);
    var made = (await repo.loadGroups()).firstWhere(
      (g) => g.name == 'Thursday tennis',
    );
    expect(made.kind, GroupKind.sport);
    expect(made.sport, Sport.baseball);
    expect(made.typeLabel, 'Baseball');

    // Change the sport later; Padel switches the group to a Padel group.
    await repo.setGroupSport(made.id, Sport.padel);
    made = (await repo.loadGroups()).firstWhere((g) => g.id == made.id);
    expect(made.kind, GroupKind.padel);
    expect(made.sport, Sport.padel);
  });
}
