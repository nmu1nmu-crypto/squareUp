import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:squared/src/app.dart';
import 'package:squared/src/auth/auth_service.dart';
import 'package:squared/src/data/demo_repository.dart';

/// Remembers who the joiner said they were.
class _SpyRepository extends DemoRepository {
  final claims = <String?>[];

  @override
  Future<String> acceptInvite(String token, {String? claimMemberId}) {
    claims.add(claimMemberId);
    return super.acceptInvite(token, claimMemberId: claimMemberId);
  }
}

Future<_SpyRepository> _start(WidgetTester tester) async {
  tester.view.physicalSize = const Size(1170, 2532);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  final repo = _SpyRepository();
  await tester.pumpWidget(
    SquaredApp(auth: DemoAuthService()..enterDemo(), repository: repo),
  );
  await tester.pumpAndSettle();
  return repo;
}

void _go(WidgetTester tester, String location) =>
    GoRouter.of(tester.element(find.byType(Scaffold).first)).go(location);

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('a friend added by name picks their name and takes over', (
    tester,
  ) async {
    final repo = await _start(tester);
    final greece = (await repo.loadGroups()).firstWhere(
      (g) => g.name == 'Greece Trip',
    );
    final link = await repo.inviteLink(greece.id);
    _go(tester, link.path);
    await tester.pumpAndSettle();

    expect(find.text('Which one is you?'), findsOneWidget);
    expect(find.text("I'm Sarah"), findsOneWidget);
    expect(find.text("I'm Tom"), findsNothing); // Already on squareUp365.
    final join = tester.widget<FilledButton>(
      find.byKey(const Key('join-group')),
    );
    expect(join.onPressed, isNull, reason: 'pick a name first');

    await tester.tap(find.text("I'm Sarah"));
    await tester.pumpAndSettle();
    expect(find.text('Join as Sarah'), findsOneWidget);
    await tester.ensureVisible(find.byKey(const Key('join-group')));
    await tester.tap(find.byKey(const Key('join-group')));
    await tester.pumpAndSettle();
    expect(repo.claims, ['sarah1']);
  });

  testWidgets("someone not on the list joins as a new person", (tester) async {
    final repo = await _start(tester);
    final greece = (await repo.loadGroups()).firstWhere(
      (g) => g.name == 'Greece Trip',
    );
    _go(tester, (await repo.inviteLink(greece.id)).path);
    await tester.pumpAndSettle();
    await tester.tap(find.text("I'm not on the list"));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('join-group')));
    await tester.tap(find.byKey(const Key('join-group')));
    await tester.pumpAndSettle();
    expect(repo.claims, [null]);
  });

  testWidgets('a link made for Sarah joins as Sarah without asking', (
    tester,
  ) async {
    final repo = await _start(tester);
    final link = await repo.memberInviteLink('sarah1');
    _go(tester, link.path);
    await tester.pumpAndSettle();
    expect(find.text('Which one is you?'), findsNothing);
    expect(find.textContaining('Join as Sarah'), findsOneWidget);
    await tester.tap(find.byKey(const Key('join-group')));
    await tester.pumpAndSettle();
    expect(repo.claims, [null]); // The link itself says who they are.
  });

  testWidgets('People sheet: Invite next to a name opens their own link', (
    tester,
  ) async {
    final repo = await _start(tester);
    final greece = (await repo.loadGroups()).firstWhere(
      (g) => g.name == 'Greece Trip',
    );
    _go(tester, '/groups/${greece.id}/invite?member=sarah1');
    await tester.pumpAndSettle();
    expect(find.text('Invite Sarah'), findsOneWidget);
    expect(find.textContaining('This link is just for Sarah'), findsOneWidget);
    expect(find.byKey(const Key('change-link')), findsNothing);
    final url = tester
        .widget<SelectableText>(find.byKey(const Key('invite-url')))
        .data!;
    expect(url, (await repo.memberInviteLink('sarah1')).toString());
  });
}
