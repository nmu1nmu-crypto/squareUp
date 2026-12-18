import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../app_scope.dart';
import '../push/push_service.dart';

/// The bell on Home. A red badge counts what other members added, edited or
/// deleted since the bell was last opened; opening it clears the badge.
class NotificationBell extends StatelessWidget {
  const NotificationBell({super.key});

  @override
  Widget build(BuildContext context) {
    final repo = AppScope.of(context).repository;
    return ListenableBuilder(
      listenable: repo,
      builder: (context, _) => FutureBuilder<int>(
        future: repo.unreadCount().then((n) {
          // Keep the app icon's number in step with the bell.
          PushService.current?.setBadge(n);
          return n;
        }),
        builder: (context, snap) {
          final count = snap.data ?? 0;
          return IconButton(
            key: const Key('notification-bell'),
            tooltip: count == 0 ? 'Notifications' : '$count new notifications',
            iconSize: 28,
            onPressed: () => context.push('/notifications'),
            icon: Badge(
              isLabelVisible: count > 0,
              label: Text(count > 9 ? '9+' : '$count'),
              backgroundColor: const Color(0xFFE5484D),
              child: Icon(
                count > 0
                    ? Icons.notifications_rounded
                    : Icons.notifications_none_rounded,
              ),
            ),
          );
        },
      ),
    );
  }
}
