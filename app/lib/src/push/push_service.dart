import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../config.dart';
import '../data/repository.dart';

/// Push notifications, sent by the server's send-push function: straight to
/// Apple on iPhone (no Firebase there), through Firebase Cloud Messaging on
/// Android. The native halves are PushPlugin in ios/Runner/AppDelegate.swift
/// and android/app/src/main/kotlin/.../PushPlugin.kt; both speak the same
/// channel, so this class doesn't care which phone it is on.
///
/// After sign-in it asks once for permission. If the person allows it, the
/// phone's push address is saved with register_push_device so the server
/// can reach it. If they say no (or turn notifications off later in iOS
/// Settings), nothing is sent to this phone; the bell in the app still
/// counts what's new. An Android build made without the Firebase config
/// says 'unavailable' and is left alone.
class PushService {
  PushService({
    required this.repository,
    required this.onOpen,
    @visibleForTesting MethodChannel? channel,
    @visibleForTesting bool? supported,
  }) : _channel = channel ?? const MethodChannel('squareup/push'),
       supported =
           supported ??
           (!kIsWeb &&
               (defaultTargetPlatform == TargetPlatform.iOS ||
                   defaultTargetPlatform == TargetPlatform.android) &&
               AppConfig.hasBackend);

  final SquaredRepository repository;

  /// Opens what a tapped notification is about. Gets the push's data, e.g.
  /// {group_id: ..., kind: expense_added}.
  final void Function(Map<String, Object?> data) onOpen;

  final MethodChannel _channel;

  /// What the server calls this phone: 'ios' or 'android'.
  @visibleForTesting
  String get platform =>
      defaultTargetPlatform == TargetPlatform.android ? 'android' : 'ios';

  final bool supported;
  bool _started = false;

  /// The running app's service, so screens can update the icon badge.
  static PushService? current;

  /// Call when someone is signed in. Safe to call again (for example after
  /// signing in as someone else): the phone is then saved for them.
  Future<void> start() async {
    if (!supported) return;
    try {
      if (!_started) {
        _started = true;
        _channel.setMethodCallHandler(_fromPhone);
        final status = await _channel.invokeMethod<String>('status');
        if (status == 'unavailable') {
          _started = false;
          return;
        }
        if (status == 'notDetermined') {
          await _channel.invokeMethod<bool>('requestPermission');
        } else {
          await _channel.invokeMethod<void>('register');
        }
        final tap = await _channel.invokeMapMethod<String, Object?>('takeTap');
        if (tap != null) onOpen(tap);
      } else {
        await _channel.invokeMethod<void>('register');
      }
    } on PlatformException catch (e) {
      debugPrint('Push setup failed: $e');
    } on MissingPluginException {
      // Not on a phone build (tests, web).
    }
  }

  /// The number on the app icon.
  Future<void> setBadge(int count) async {
    if (!supported || !_started) return;
    try {
      await _channel.invokeMethod<void>('setBadge', count);
    } on PlatformException catch (_) {
    } on MissingPluginException catch (_) {}
  }

  Future<Object?> _fromPhone(MethodCall call) async {
    switch (call.method) {
      case 'onToken':
        try {
          await repository.registerPushDevice(
            call.arguments as String,
            platform,
          );
        } catch (e) {
          debugPrint('Could not save push address: $e');
        }
      case 'onMessage':
        // Someone changed something: the bell and lists should catch up.
        repository.refresh();
      case 'onTap':
        repository.refresh();
        onOpen(Map<String, Object?>.from(call.arguments as Map));
    }
    return null;
  }
}
