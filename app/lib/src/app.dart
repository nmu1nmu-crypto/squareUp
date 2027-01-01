import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import 'android_text.dart';
import 'app_scope.dart';
import 'appearance.dart';
import 'auth/auth_service.dart';
import 'auth/sign_in_screen.dart';
import 'data/repository.dart';
import 'screens/account_screen.dart';
import 'screens/activity_screen.dart';
import 'screens/add_expense_screen.dart';
import 'screens/add_members_screen.dart';
import 'screens/booking_emails_screen.dart';
import 'screens/edit_split_screen.dart';
import 'screens/create_group_screen.dart';
import 'screens/get_paid_screen.dart';
import 'screens/group_extras.dart';
import 'screens/group_screen.dart';
import 'screens/groups_split.dart';
import 'screens/home_screen.dart';
import 'screens/info_screens.dart';
import 'screens/notifications_screen.dart';
import 'screens/join_group_screen.dart';
import 'screens/profile_screen.dart';
import 'screens/search_screen.dart';
import 'screens/settle_up_screen.dart';
import 'screens/settled_groups_screen.dart';
import 'screens/spending_screen.dart';
import 'theme.dart';
import 'push/push_service.dart';
import 'widgets/app_lock.dart';
import 'widgets/app_shell.dart';

class SquaredApp extends StatefulWidget {
  const SquaredApp({
    super.key,
    required this.auth,
    required this.repository,
    this.appearance,
  });

  final AuthService auth;
  final SquaredRepository repository;

  /// Light/dark choice. Defaults to following the phone.
  final Appearance? appearance;

  @override
  State<SquaredApp> createState() => _SquaredAppState();
}

class _SquaredAppState extends State<SquaredApp> with WidgetsBindingObserver {
  DateTime? _awaySince;

  late final PushService _push = PushService(
    repository: widget.repository,
    onOpen: _openFromPush,
  );

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    PushService.current = _push;
    widget.auth.addListener(_startPush);
    _startPush();
  }

  /// Once someone is signed in, ask for push permission (first time only)
  /// and save this phone for them.
  void _startPush() {
    final signedIn = widget.auth.isSignedIn;
    if (signedIn && !_pushSignedIn) _push.start();
    _pushSignedIn = signedIn;
  }

  bool _pushSignedIn = false;

  /// A tapped notification opens its group, or the bell list.
  void _openFromPush(Map<String, Object?> data) {
    final group = data['group_id'];
    _router.go(
      group is String && group.isNotEmpty ? '/groups/$group' : '/notifications',
    );
  }

  /// Coming back to the app after a while: fetch fresh data, as friends may
  /// have added expenses in the meantime.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) _awaySince ??= DateTime.now();
    if (state == AppLifecycleState.resumed) {
      final since = _awaySince;
      _awaySince = null;
      if (since != null &&
          DateTime.now().difference(since) > SquaredRepository.keepFor) {
        widget.repository.refresh();
      }
    }
  }

  final _rootKey = GlobalKey<NavigatorState>();
  late final Appearance _appearance = widget.appearance ?? Appearance();

  late final GoRouter _router = GoRouter(
    navigatorKey: _rootKey,
    refreshListenable: widget.auth,
    // A link the routes don't know, such as app.squared://open/join/<code>
    // from the invite page's "Open in squareUp365" button (some phones hand the
    // whole address over, scheme and all) or a sign-in callback. An invite
    // goes to its join screen; anything else goes Home instead of an error.
    onException: (_, state, router) =>
        router.go(inviteLocation(state.uri) ?? '/'),
    redirect: (context, state) {
      final signingIn = state.matchedLocation == '/sign-in';
      if (!widget.auth.isSignedIn) {
        if (signingIn) return null;
        // Opened from an invite link: join straight after signing in.
        if (state.matchedLocation.startsWith('/join/')) {
          return Uri(
            path: '/sign-in',
            queryParameters: {'next': state.matchedLocation},
          ).toString();
        }
        return '/sign-in';
      }
      if (signingIn) {
        final next = state.uri.queryParameters['next'];
        return next != null && next.startsWith('/join/') ? next : '/';
      }
      return null;
    },
    routes: [
      GoRoute(path: '/sign-in', builder: (_, _) => const SignInScreen()),
      GoRoute(
        path: '/join/:token',
        parentNavigatorKey: _rootKey,
        builder: (_, state) =>
            JoinGroupScreen(token: state.pathParameters['token']!),
      ),
      GoRoute(
        path: '/add',
        parentNavigatorKey: _rootKey,
        pageBuilder: (_, state) => MaterialPage(
          fullscreenDialog: true,
          child: AddExpenseScreen(groupId: state.uri.queryParameters['group']),
        ),
      ),
      GoRoute(
        path: '/new-group',
        parentNavigatorKey: _rootKey,
        pageBuilder: (_, _) => const MaterialPage(
          fullscreenDialog: true,
          child: CreateGroupScreen(),
        ),
      ),
      GoRoute(
        path: '/search',
        parentNavigatorKey: _rootKey,
        builder: (_, _) => const SearchScreen(),
      ),
      GoRoute(
        path: '/spending',
        parentNavigatorKey: _rootKey,
        builder: (_, state) =>
            SpendingScreen(groupId: state.uri.queryParameters['group']),
      ),
      GoRoute(
        path: '/account',
        parentNavigatorKey: _rootKey,
        builder: (_, _) => const AccountScreen(),
      ),
      GoRoute(
        path: '/settled-groups',
        parentNavigatorKey: _rootKey,
        builder: (_, _) => const SettledGroupsScreen(),
      ),
      GoRoute(
        path: '/get-paid',
        parentNavigatorKey: _rootKey,
        builder: (_, _) => const GetPaidScreen(),
      ),
      GoRoute(
        path: '/notifications',
        parentNavigatorKey: _rootKey,
        builder: (_, _) => const NotificationsScreen(),
      ),
      GoRoute(
        path: '/help',
        parentNavigatorKey: _rootKey,
        builder: (_, _) => const HelpScreen(),
      ),
      GoRoute(
        path: '/privacy',
        parentNavigatorKey: _rootKey,
        builder: (_, _) => const PrivacyScreen(),
      ),
      StatefulShellRoute.indexedStack(
        builder: (_, _, shell) => AppShell(shell: shell),
        branches: [
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/',
                builder: (_, _) => const HomeScreen(),
                routes: [
                  GoRoute(
                    path: 'settle',
                    builder: (_, _) => const SettleUpScreen(),
                  ),
                ],
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              // Wide screens show the list beside the open group.
              ShellRoute(
                builder: (_, state, child) =>
                    GroupsSplit(openId: _openGroupId(state.uri), child: child),
                routes: [
                  GoRoute(
                    path: '/groups',
                    builder: (_, _) => const GroupsHome(),
                    routes: [
                      GoRoute(
                        path: ':id',
                        builder: (_, state) =>
                            GroupScreen(groupId: state.pathParameters['id']!),
                        routes: [
                          GoRoute(
                            path: 'invite',
                            parentNavigatorKey: _rootKey,
                            builder: (_, state) => InviteLinkScreen(
                              groupId: state.pathParameters['id']!,
                              memberId: state.uri.queryParameters['member'],
                            ),
                          ),
                          GoRoute(
                            path: 'add-members',
                            parentNavigatorKey: _rootKey,
                            builder: (_, state) => AddMembersScreen(
                              groupId: state.pathParameters['id']!,
                            ),
                          ),
                          GoRoute(
                            path: 'emails',
                            parentNavigatorKey: _rootKey,
                            builder: (_, state) => BookingEmailsScreen(
                              groupId: state.pathParameters['id']!,
                            ),
                          ),
                          GoRoute(
                            path: 'expenses/:eid/split',
                            parentNavigatorKey: _rootKey,
                            builder: (_, state) => EditSplitScreen(
                              groupId: state.pathParameters['id']!,
                              expenseId: state.pathParameters['eid']!,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ],
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/activity',
                builder: (_, _) => const ActivityScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/profile',
                builder: (_, _) => const ProfileScreen(),
              ),
            ],
          ),
        ],
      ),
    ],
  );

  /// The group id in a /groups/:id/... location.
  static String? _openGroupId(Uri uri) {
    final p = uri.pathSegments;
    return p.length >= 2 && p[0] == 'groups' ? p[1] : null;
  }

  final _light = buildTheme(Brightness.light);
  final _dark = buildTheme(Brightness.dark);

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.auth.removeListener(_startPush);
    if (identical(PushService.current, _push)) PushService.current = null;
    _router.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AppScope(
      auth: widget.auth,
      repository: widget.repository,
      appearance: _appearance,
      child: ValueListenableBuilder<ThemeMode>(
        valueListenable: _appearance,
        builder: (context, mode, _) => MaterialApp.router(
          title: 'squareUp365',
          debugShowCheckedModeBanner: false,
          theme: _light,
          darkTheme: _dark,
          themeMode: mode,
          routerConfig: _router,
          builder: (context, child) =>
              AndroidText(child: AppLockGate(child: child!)),
        ),
      ),
    );
  }
}

final _invitePath = RegExp(r'/join/([A-Za-z0-9_-]{6,64})/?(?:[?#]|$)');

/// The app's join route for an invite link in any form
/// (`https://squareup365.com/join/<code>`, `app.squared://open/join/<code>`),
/// or null if [uri] isn't one.
String? inviteLocation(Uri uri) {
  final m = _invitePath.firstMatch(uri.toString());
  return m == null ? null : '/join/${m[1]}';
}
