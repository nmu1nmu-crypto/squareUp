import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:squared/src/app_scope.dart';
import 'package:squared/src/appearance.dart';
import 'package:squared/src/auth/auth_service.dart';
import 'package:squared/src/auth/sign_in_screen.dart';
import 'package:squared/src/data/demo_repository.dart';
import 'package:squared/src/theme.dart';

/// A signed-out real (non-demo) sign-in, recording password attempts.
class _FakeAuth extends DemoAuthService {
  (String, String)? passwordSignIn;
  @override
  bool get isDemo => false;
  @override
  Future<void> signInWithPassword(String email, String password) async =>
      passwordSignIn = (email, password);
}

void main() {
  testWidgets('the review account can sign in with a password', (tester) async {
    final auth = _FakeAuth();
    await tester.pumpWidget(
      AppScope(
        auth: auth,
        repository: DemoRepository(),
        appearance: Appearance(ThemeMode.light),
        child: MaterialApp(theme: buildTheme(), home: const SignInScreen()),
      ),
    );

    expect(find.byKey(const Key('password')), findsNothing);
    // With Google offered too (Android, like iPhone) the toggle sits below
    // the fold of the test screen.
    await tester.scrollUntilVisible(
      find.byKey(const Key('toggle-password')),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.byKey(const Key('toggle-password')));
    await tester.pump();

    await tester.enterText(find.byType(TextField).first, 'review@example.com');
    await tester.enterText(find.byKey(const Key('password')), 'secret123');
    await tester.scrollUntilVisible(
      find.text('Sign in'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('Sign in'));
    await tester.pump();

    expect(auth.passwordSignIn, ('review@example.com', 'secret123'));
  });
}
