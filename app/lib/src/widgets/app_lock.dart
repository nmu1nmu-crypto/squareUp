import 'package:flutter/foundation.dart';
import 'package:local_auth/local_auth.dart';
import 'package:material_ui/material_ui.dart';

import '../auth/sign_in_screen.dart' show SquaredLogo;
import '../data/local_prefs.dart';
import '../theme.dart';

/// Covers the app with a lock screen when "Lock with Face ID" is on: at launch
/// and whenever the app comes back after being in the background.
class AppLockGate extends StatefulWidget {
  const AppLockGate({super.key, required this.child});
  final Widget child;

  @override
  State<AppLockGate> createState() => _AppLockGateState();
}

class _AppLockGateState extends State<AppLockGate> with WidgetsBindingObserver {
  bool _locked = false;
  bool _asking = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _lockIfEnabled();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) _lockIfEnabled(ask: false);
    if (state == AppLifecycleState.resumed && _locked) _unlock();
  }

  Future<void> _lockIfEnabled({bool ask = true}) async {
    if (kIsWeb || !await LocalPrefs.appLock()) return;
    if (!mounted) return;
    setState(() => _locked = true);
    if (ask) await _unlock();
  }

  Future<void> _unlock() async {
    if (_asking) return;
    _asking = true;
    try {
      final ok = await LocalAuthentication().authenticate(
        localizedReason: 'Unlock squareUp365',
      );
      if (ok && mounted) setState(() => _locked = false);
    } catch (_) {
      // No biometrics or passcode set up: don't lock people out.
      if (mounted) setState(() => _locked = false);
    } finally {
      _asking = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        widget.child,
        if (_locked)
          Positioned.fill(
            child: Material(
              color: context.sq.canvas,
              child: SafeArea(
                child: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const SquaredLogo(size: 72),
                      const SizedBox(height: 20),
                      Text(
                        'squareUp365 is locked',
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                      const SizedBox(height: 20),
                      FilledButton.icon(
                        style: FilledButton.styleFrom(
                          minimumSize: const Size(200, 52),
                        ),
                        onPressed: _unlock,
                        icon: const Icon(Icons.lock_open_rounded),
                        label: const Text('Unlock'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// True if the phone can check Face ID, Touch ID or a passcode.
Future<bool> canUseAppLock() async {
  try {
    return await LocalAuthentication().isDeviceSupported();
  } catch (_) {
    return false;
  }
}

/// Confirms it's really the owner before turning the lock on or off.
Future<bool> confirmOwner(String reason) async {
  try {
    return await LocalAuthentication().authenticate(localizedReason: reason);
  } catch (_) {
    return false;
  }
}
