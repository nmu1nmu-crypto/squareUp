import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:squared/src/app_scope.dart';
import 'package:squared/src/appearance.dart';
import 'package:squared/src/auth/auth_service.dart';
import 'package:squared/src/data/demo_repository.dart';
import 'package:squared/src/screens/profile_screen.dart';
import 'package:squared/src/theme.dart';

class _Auth extends DemoAuthService {
  _Auth(this.result, this.log, {this.apple = true});
  final AppleDisconnect result;
  final List<String> log;
  final bool apple;

  @override
  List<String> get signInMethods => [apple ? 'Apple' : 'Google'];
  @override
  Future<AppleDisconnect> disconnectApple() async {
    log.add('apple');
    return result;
  }

  @override
  Future<void> signOut() async => log.add('sign out');
}

class _Repo extends DemoRepository {
  _Repo(this.log);
  final List<String> log;
  @override
  Future<void> deleteAccount() async => log.add('delete');
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<List<String>> deleteWith(
    WidgetTester tester,
    AppleDisconnect result, {
    bool apple = true,
  }) async {
    final log = <String>[];
    await tester.pumpWidget(
      AppScope(
        auth: _Auth(result, log, apple: apple),
        repository: _Repo(log),
        appearance: Appearance(ThemeMode.light),
        child: MaterialApp(theme: buildTheme(), home: const ProfileScreen()),
      ),
    );
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Delete account'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(find.text('Delete account'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete account'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('confirm-delete')));
    await tester.pumpAndSettle();
    return log;
  }

  testWidgets('Apple is disconnected before the account goes', (tester) async {
    final log = await deleteWith(tester, AppleDisconnect.done);
    expect(log, ['apple', 'delete', 'sign out']);
    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets('other sign-ins never see Apple', (tester) async {
    final log = await deleteWith(tester, AppleDisconnect.done, apple: false);
    expect(log, ['delete', 'sign out']);
  });

  testWidgets('if Apple fails the account still goes, with what to do next', (
    tester,
  ) async {
    final log = await deleteWith(tester, AppleDisconnect.byHand);
    expect(log, ['apple', 'delete', 'sign out']);
    expect(find.textContaining('in your Apple Account'), findsOneWidget);
  });

  testWidgets('closing the Apple sheet can keep the account', (tester) async {
    final log = await deleteWith(tester, AppleDisconnect.cancelled);
    expect(log, ['apple']);
    await tester.tap(find.byKey(const Key('keep-account')));
    await tester.pumpAndSettle();
    expect(log, ['apple']);
  });

  testWidgets('closing the Apple sheet can still delete', (tester) async {
    final log = await deleteWith(tester, AppleDisconnect.cancelled);
    await tester.tap(find.byKey(const Key('delete-without-apple')));
    await tester.pumpAndSettle();
    expect(log, ['apple', 'delete', 'sign out']);
    expect(find.textContaining('in your Apple Account'), findsOneWidget);
  });
}
