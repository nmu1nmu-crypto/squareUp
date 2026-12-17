import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import 'app_scope.dart';
import 'auth/auth_service.dart';
import 'auth/sign_in_screen.dart';
import 'data/repository.dart';
import 'screens/add_expense_screen.dart';
import 'screens/group_screen.dart';
import 'screens/home_screen.dart';
import 'screens/settings_screen.dart';
import 'theme.dart';

class SquaredApp extends StatefulWidget {
  const SquaredApp({super.key, required this.auth, required this.repository});

  final AuthService auth;
  final SquaredRepository repository;

  @override
  State<SquaredApp> createState() => _SquaredAppState();
}

class _SquaredAppState extends State<SquaredApp> {
  late final GoRouter _router = GoRouter(
    refreshListenable: widget.auth,
    redirect: (context, state) {
      final signingIn = state.matchedLocation == '/sign-in';
      if (!widget.auth.isSignedIn) return signingIn ? null : '/sign-in';
      if (signingIn) return '/';
      return null;
    },
    routes: [
      GoRoute(path: '/sign-in', builder: (_, _) => const SignInScreen()),
      GoRoute(
        path: '/',
        builder: (_, _) => const HomeScreen(),
        routes: [
          GoRoute(
            path: 'add',
            pageBuilder: (_, state) => MaterialPage(
              fullscreenDialog: true,
              child: AddExpenseScreen(
                groupId: state.uri.queryParameters['group'],
              ),
            ),
          ),
          GoRoute(path: 'settings', builder: (_, _) => const SettingsScreen()),
          GoRoute(
            path: 'groups/:id',
            builder: (_, state) =>
                GroupScreen(groupId: state.pathParameters['id']!),
          ),
        ],
      ),
    ],
  );

  @override
  void dispose() {
    _router.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AppScope(
      auth: widget.auth,
      repository: widget.repository,
      child: MaterialApp.router(
        title: 'squareUp',
        debugShowCheckedModeBanner: false,
        theme: buildTheme(Brightness.light),
        darkTheme: buildTheme(Brightness.dark),
        themeMode: ThemeMode.system,
        routerConfig: _router,
      ),
    );
  }
}
