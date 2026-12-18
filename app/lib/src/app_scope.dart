import 'package:material_ui/material_ui.dart';

import 'appearance.dart';
import 'auth/auth_service.dart';
import 'data/repository.dart';

/// Makes the auth service and repository available to every screen.
class AppScope extends InheritedWidget {
  const AppScope({
    super.key,
    required this.auth,
    required this.repository,
    required this.appearance,
    required super.child,
  });

  final AuthService auth;
  final SquaredRepository repository;

  /// The light/dark choice.
  final Appearance appearance;

  static AppScope of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AppScope>()!;

  @override
  bool updateShouldNotify(AppScope oldWidget) =>
      auth != oldWidget.auth ||
      repository != oldWidget.repository ||
      appearance != oldWidget.appearance;
}
