import 'package:material_ui/material_ui.dart';

import 'auth/auth_service.dart';
import 'data/repository.dart';

/// Makes the auth service and repository available to every screen.
class AppScope extends InheritedWidget {
  const AppScope({
    super.key,
    required this.auth,
    required this.repository,
    required super.child,
  });

  final AuthService auth;
  final SquaredRepository repository;

  static AppScope of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AppScope>()!;

  @override
  bool updateShouldNotify(AppScope oldWidget) =>
      auth != oldWidget.auth || repository != oldWidget.repository;
}
