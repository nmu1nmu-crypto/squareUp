import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:squared/src/app.dart';
import 'package:squared/src/auth/auth_service.dart';
import 'package:squared/src/config.dart';
import 'package:squared/src/data/demo_repository.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('invite links use our own site, not squareup.pages.dev', () {
    expect(AppConfig.inviteBaseUrl, 'https://squareup365.com');
    expect(AppConfig.inviteHost, isNot(AppConfig.blockedInviteHost));
  });

  // squareup.pages.dev is a stranger's gambling site. Only the guards that
  // refuse it may name it.
  test('no app code links to squareup.pages.dev', () {
    const allowed = {'config.dart', 'build.gradle.kts'};
    final hits = [
      for (final dir in ['lib', 'android', 'ios', 'web'])
        if (Directory(dir).existsSync())
          for (final f in Directory(dir).listSync(recursive: true))
            if (f is File &&
                !allowed.contains(f.uri.pathSegments.last) &&
                !f.path.contains('/build/') &&
                !f.path.contains('/Pods/') &&
                RegExp(r'\.(dart|kts|xml|plist|entitlements|html|js|json)$')
                    .hasMatch(f.path) &&
                f.readAsStringSync().contains('squareup.pages.dev'))
              f.path,
    ];
    expect(hits, isEmpty);
  });

  testWidgets('an invite link opened while signed out joins after sign-in', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final repo = DemoRepository();
    final auth = DemoAuthService();
    await tester.pumpWidget(SquaredApp(auth: auth, repository: repo));
    await tester.pumpAndSettle();

    final groups = await repo.loadGroups();
    final greece = groups.firstWhere((g) => g.name == 'Greece Trip');
    final link = await repo.inviteLink(greece.id);
    expect(link.host, 'squareup365.com');

    GoRouter.of(tester.element(find.byType(Scaffold).first)).go(link.path);
    await tester.pumpAndSettle();
    expect(find.text('Try the demo'), findsOneWidget); // Sign in first.

    auth.enterDemo();
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('join-group-name')), findsOneWidget);
    expect(find.text('Greece Trip'), findsOneWidget);

    await tester.tap(find.byKey(const Key('join-group')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('join-group')), findsNothing);
    expect(find.text('Greece Trip'), findsWidgets); // The group page.
  });

  testWidgets('an unknown invite says it has expired', (tester) async {
    final auth = DemoAuthService()..enterDemo();
    await tester.pumpWidget(
      SquaredApp(auth: auth, repository: DemoRepository()),
    );
    await tester.pumpAndSettle();
    GoRouter.of(tester.element(find.byType(Scaffold).first))
        .go('/join/nope123');
    await tester.pumpAndSettle();
    expect(find.text('This invite has expired'), findsOneWidget);
  });
}
