import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:squared/src/data/demo_repository.dart';
import 'package:squared/src/data/models.dart';
import 'package:squared/src/data/supabase_repository.dart';
import 'package:squared/src/push/push_service.dart';
import 'package:squared/src/screens/notifications_screen.dart';
import 'package:squared_core/squared_core.dart';

import 'free_features_test.dart' show start;

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('notification wording', () {
    AppNotification n(String kind, {String? other}) => AppNotification(
      id: '1',
      kind: kind,
      groupId: 'g',
      groupName: 'Padel',
      actorName: 'Sam',
      at: DateTime(2026, 12, 18),
      description: 'Court booking',
      amount: Money(4000, 'GBP'),
      otherName: other,
    );

    test('expenses and payments', () {
      expect(n('expense_added').message, 'Sam added Court booking (£40.00)');
      expect(n('expense_updated').message, 'Sam edited Court booking (£40.00)');
      expect(
        n('expense_deleted').message,
        'Sam deleted Court booking (£40.00)',
      );
      expect(
        n('payment_added', other: 'Naeem').message,
        'Sam recorded a payment to Naeem (£40.00)',
      );
      expect(n('member_joined').message, 'Sam joined the group');
    });

    test('time ago', () {
      final now = DateTime(2026, 12, 18, 12);
      expect(timeAgo(now, now: now), 'Just now');
      expect(
        timeAgo(now.subtract(const Duration(minutes: 5)), now: now),
        '5m ago',
      );
      expect(
        timeAgo(now.subtract(const Duration(hours: 3)), now: now),
        '3h ago',
      );
    });
  });

  test('activity rows name people as the group knows them', () {
    final group = GroupDetail(
      summary: GroupSummary(
        id: 'g1',
        name: 'Padel',
        memberCount: 2,
        createdAt: DateTime(2026),
        balances: const {},
        myMemberId: 'm1',
      ),
      members: const [
        Member(id: 'm1', name: 'Naeem', userId: 'u1', isMe: true),
        Member(id: 'm2', name: 'Sam', userId: 'u2'),
      ],
      expenses: const [],
      payments: const [],
      defaultCurrency: 'GBP',
    );
    Map<String, dynamic> row(String at) => {
      'id': 7,
      'group_id': 'g1',
      'actor_id': 'u2',
      'kind': 'expense_deleted',
      'summary': {
        'description': 'Balls',
        'amount_minor': 1250,
        'currency': 'GBP',
      },
      'created_at': at,
    };
    final fresh = notificationFromRow(
      row('2026-12-18T19:00:00Z'),
      group,
      DateTime.utc(2026, 12, 18, 18),
    );
    expect(fresh.message, 'Sam deleted Balls (£12.50)');
    expect(fresh.unread, isTrue);
    expect(fresh.groupName, 'Padel');

    final seen = notificationFromRow(
      row('2026-12-18T17:00:00Z'),
      group,
      DateTime.utc(2026, 12, 18, 18),
    );
    expect(seen.unread, isFalse);
    // Never cleared: everything is new.
    expect(
      notificationFromRow(row('2026-01-01T00:00:00Z'), group, null).unread,
      isTrue,
    );
  });

  testWidgets('the bell shows a badge until it is opened', (tester) async {
    final repo = await start(tester);
    final unread = await repo.unreadCount();
    expect(unread, greaterThan(0));

    final bell = find.byKey(const Key('notification-bell'));
    expect(
      find.descendant(of: bell, matching: find.text('$unread')),
      findsOneWidget,
    );

    await tester.tap(bell);
    await tester.pumpAndSettle();
    expect(find.text('Notifications'), findsOneWidget);
    // The ones that were new stay highlighted while the list is open.
    expect(find.byKey(const Key('unread-dot')), findsNWidgets(unread));
    expect(find.textContaining(' added '), findsWidgets);
    expect(await repo.unreadCount(), 0);

    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: bell, matching: find.text('$unread')),
      findsNothing,
    );
  });

  testWidgets('clear one notification with its X, or all of them', (
    tester,
  ) async {
    final repo = await start(tester);
    final before = await repo.loadNotifications();
    expect(before.length, greaterThan(1));

    await tester.tap(find.byKey(const Key('notification-bell')));
    await tester.pumpAndSettle();
    final first = before.first;
    await tester.tap(find.byKey(Key('clear-notification-${first.id}')));
    await tester.pumpAndSettle();
    expect(find.byKey(Key('notification-${first.id}')), findsNothing);
    expect(
      (await repo.loadNotifications()).map((n) => n.id),
      isNot(contains(first.id)),
    );

    await tester.tap(find.byKey(const Key('clear-all-notifications')));
    await tester.pumpAndSettle();
    expect(find.text('Clear all notifications?'), findsOneWidget);
    await tester.tap(find.byKey(const Key('confirm-clear-all')));
    await tester.pumpAndSettle();
    expect(find.textContaining("You're all caught up."), findsOneWidget);
    expect(find.byKey(const Key('clear-all-notifications')), findsNothing);
    expect(await repo.loadNotifications(), isEmpty);
    expect(await repo.unreadCount(), 0);
  });

  testWidgets('push switches on the account page', (tester) async {
    final repo = await start(tester);
    await tester.tap(find.text('Profile').last);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.byKey(const Key('account-settings')),
      200,
    );
    await tester.tap(find.byKey(const Key('account-settings')));
    await tester.pumpAndSettle();
    final sw = find.byKey(const Key('notify-expenses'));
    await tester.scrollUntilVisible(sw, 200);
    await tester.tap(sw);
    await tester.pumpAndSettle();
    expect((await repo.loadNotifySettings()).expenses, isFalse);
    expect((await repo.loadNotifySettings()).payments, isTrue);
  });

  group('push service', () {
    TestWidgetsFlutterBinding.ensureInitialized();
    const channel = MethodChannel('squareup/push');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    tearDown(() => messenger.setMockMethodCallHandler(channel, null));

    test('asks once, saves the phone, and opens a tapped group', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      final calls = <String>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call.method);
        return switch (call.method) {
          'status' => 'notDetermined',
          'requestPermission' => true,
          'takeTap' => {'group_id': 'g-padel', 'kind': 'expense_added'},
          _ => null,
        };
      });
      final repo = DemoRepository();
      final opened = <Map<String, Object?>>[];
      final push = PushService(
        repository: repo,
        onOpen: opened.add,
        channel: channel,
        supported: true,
      );
      await push.start();
      expect(calls, ['status', 'requestPermission', 'takeTap']);
      expect(opened.single['group_id'], 'g-padel');

      // The phone reports its push address: it's saved for this person.
      await messenger.handlePlatformMessage(
        'squareup/push',
        const StandardMethodCodec().encodeMethodCall(
          const MethodCall('onToken', 'abcdef0123456789'),
        ),
        (_) {},
      );
      expect(repo.pushTokens, {'abcdef0123456789': 'ios'});

      // Signing in again only refreshes, it doesn't ask again.
      calls.clear();
      await push.start();
      expect(calls, ['register']);
    });

    test('saves an Android phone as android', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      messenger.setMockMethodCallHandler(channel, (call) async {
        return switch (call.method) {
          'status' => 'authorized',
          _ => null,
        };
      });
      final repo = DemoRepository();
      final push = PushService(
        repository: repo,
        onOpen: (_) {},
        channel: channel,
        supported: true,
      );
      await push.start();
      await messenger.handlePlatformMessage(
        'squareup/push',
        const StandardMethodCodec().encodeMethodCall(
          const MethodCall('onToken', 'fcm-token-123'),
        ),
        (_) {},
      );
      expect(repo.pushTokens, {'fcm-token-123': 'android'});
    });

    test('leaves an Android build without Firebase alone', () async {
      final calls = <String>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call.method);
        return call.method == 'status' ? 'unavailable' : null;
      });
      final push = PushService(
        repository: DemoRepository(),
        onOpen: (_) {},
        channel: channel,
        supported: true,
      );
      await push.start();
      expect(calls, ['status']);
      await push.setBadge(2);
      expect(calls, ['status']);
    });

    test('does nothing where push is not supported', () async {
      final push = PushService(
        repository: DemoRepository(),
        onOpen: (_) {},
        channel: channel,
        supported: false,
      );
      await push.start();
      await push.setBadge(3);
    });
  });
}
