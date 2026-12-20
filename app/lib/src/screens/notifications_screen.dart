import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../app_scope.dart';
import '../data/models.dart';
import '../push/push_service.dart';
import '../theme.dart';
import '../widgets/common.dart';

/// What other members did in my groups, newest first. Opening it clears
/// the bell's badge; the ones that were new stay highlighted until the
/// list is reloaded. Each one can be cleared with its X (or a swipe), or
/// all at once with Clear all. Clearing only hides them for me.
class NotificationsScreen extends StatefulWidget {
  const NotificationsScreen({super.key});

  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen> {
  Future<List<AppNotification>>? _items;

  /// Cleared on this screen, hidden straight away while the server catches up.
  final _cleared = <String>{};
  bool _clearedAll = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _items ??= _load();
  }

  Future<List<AppNotification>> _load() async {
    final repo = AppScope.of(context).repository;
    final items = await repo.loadNotifications();
    if (items.any((n) => n.unread)) {
      // Seen now: clear the badge (the list on screen keeps its highlight).
      repo.markAllRead().ignore();
    }
    PushService.current?.setBadge(0);
    return items;
  }

  Future<void> _reload() async {
    AppScope.of(context).repository.refresh();
    final next = _load();
    setState(() {
      _items = next;
      _cleared.clear();
      _clearedAll = false;
    });
    await next;
  }

  Future<void> _dismiss(AppNotification n) async {
    final repo = AppScope.of(context).repository;
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _cleared.add(n.id));
    try {
      await repo.dismissNotification(n.id);
    } catch (_) {
      if (!mounted) return;
      setState(() => _cleared.remove(n.id));
      messenger.showSnackBar(
        const SnackBar(content: Text("Couldn't clear that. Try again.")),
      );
    }
  }

  Future<void> _clearAll() async {
    final repo = AppScope.of(context).repository;
    final messenger = ScaffoldMessenger.of(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Clear all notifications?'),
        content: const Text(
          'They are only cleared for you. New ones will still show up here.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            key: const Key('confirm-clear-all'),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Clear all'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _clearedAll = true);
    PushService.current?.setBadge(0);
    try {
      await repo.clearNotifications();
    } catch (_) {
      if (!mounted) return;
      setState(() => _clearedAll = false);
      messenger.showSnackBar(
        const SnackBar(content: Text("Couldn't clear them. Try again.")),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<AppNotification>>(
      future: _items,
      builder: (context, snap) {
        final items = _clearedAll
            ? const <AppNotification>[]
            : [
                for (final n in snap.data ?? const <AppNotification>[])
                  if (!_cleared.contains(n.id)) n,
              ];
        return Scaffold(
          appBar: AppBar(
            title: const Text('Notifications'),
            actions: [
              if (items.isNotEmpty)
                TextButton(
                  key: const Key('clear-all-notifications'),
                  onPressed: _clearAll,
                  child: const Text('Clear all'),
                ),
            ],
          ),
          body: _body(context, snap, items),
        );
      },
    );
  }

  Widget _body(
    BuildContext context,
    AsyncSnapshot<List<AppNotification>> snap,
    List<AppNotification> items,
  ) {
    final text = Theme.of(context).textTheme;
    if (!snap.hasData) return LoadingOrError(snap);
    if (items.isEmpty) {
      return RefreshIndicator(
        onRefresh: _reload,
        child: ListView(
          children: [
            const SizedBox(height: 120),
            Icon(
              Icons.notifications_none_rounded,
              size: 56,
              color: context.sq.mutedInk,
            ),
            const SizedBox(height: 12),
            Text(
              "You're all caught up.\nWhen friends add or delete "
              'expenses, you\'ll see it here.',
              textAlign: TextAlign.center,
              style: text.bodyLarge?.copyWith(color: context.sq.mutedInk),
            ),
          ],
        ),
      );
    }
    return RefreshIndicator(
      onRefresh: _reload,
      child: ListView.separated(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
        itemCount: items.length,
        separatorBuilder: (_, _) => const SizedBox(height: 10),
        itemBuilder: (context, i) {
          final n = items[i];
          return Dismissible(
            key: ValueKey('dismiss-${n.id}'),
            onDismissed: (_) => _dismiss(n),
            child: _NotificationTile(n, onClear: () => _dismiss(n)),
          );
        },
      ),
    );
  }
}

class _NotificationTile extends StatelessWidget {
  const _NotificationTile(this.n, {required this.onClear});
  final AppNotification n;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final sq = context.sq;
    final (icon, color) = switch (n.kind) {
      'expense_added' ||
      'expense_restored' => (Icons.receipt_long_rounded, sq.green),
      'expense_updated' => (Icons.edit_rounded, const Color(0xFF3B82F6)),
      'expense_deleted' => (Icons.delete_outline_rounded, sq.owe),
      'payment_added' => (Icons.handshake_rounded, const Color(0xFF3F987C)),
      'payment_deleted' => (Icons.money_off_rounded, sq.owe),
      _ => (Icons.person_add_alt_1_rounded, const Color(0xFF8B5CF6)),
    };
    return SoftCard(
      key: Key('notification-${n.id}'),
      padding: const EdgeInsets.fromLTRB(14, 14, 4, 14),
      color: n.unread ? sq.mint : null,
      onTap: () => context.go('/groups/${n.groupId}'),
      child: Row(
        children: [
          CategoryTile(icon, color, size: 44),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  n.message,
                  style: text.titleSmall?.copyWith(
                    fontWeight: n.unread ? FontWeight.w700 : FontWeight.w500,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '${n.groupName} · ${timeAgo(n.at)}',
                  style: text.bodySmall?.copyWith(color: sq.mutedInk),
                ),
              ],
            ),
          ),
          if (n.unread)
            Container(
              key: const Key('unread-dot'),
              width: 10,
              height: 10,
              margin: const EdgeInsets.only(left: 8),
              decoration: const BoxDecoration(
                color: Color(0xFFE5484D),
                shape: BoxShape.circle,
              ),
            ),
          IconButton(
            key: Key('clear-notification-${n.id}'),
            tooltip: 'Clear',
            visualDensity: VisualDensity.compact,
            onPressed: onClear,
            icon: Icon(Icons.close_rounded, size: 20, color: sq.mutedInk),
          ),
        ],
      ),
    );
  }
}

/// "Just now", "5m ago", "3h ago", then the friendly date.
String timeAgo(DateTime at, {DateTime? now}) {
  final d = (now ?? DateTime.now()).difference(at);
  if (d.inMinutes < 1) return 'Just now';
  if (d.inMinutes < 60) return '${d.inMinutes}m ago';
  if (d.inHours < 24) return '${d.inHours}h ago';
  return friendlyDate(at);
}
