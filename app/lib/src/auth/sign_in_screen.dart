import 'package:material_ui/material_ui.dart';

import '../app_scope.dart';
import '../theme.dart';
import 'auth_service.dart';

class SignInScreen extends StatefulWidget {
  const SignInScreen({super.key});

  @override
  State<SignInScreen> createState() => _SignInScreenState();
}

class _SignInScreenState extends State<SignInScreen> {
  final _email = TextEditingController();
  bool _busy = false;
  bool _linkSent = false;

  @override
  void dispose() {
    _email.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() action) async {
    setState(() => _busy = true);
    try {
      await action();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Could not sign in: $e')));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = AppScope.of(context).auth;
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;

    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(24, 48, 24, 24),
          children: [
            const Align(alignment: Alignment.centerLeft, child: SquaredLogo()),
            const SizedBox(height: 28),
            Text('Squared', style: text.displaySmall),
            const SizedBox(height: 8),
            Text(
              'Split costs with friends.\nFree, simple, no ads.',
              style: text.titleMedium?.copyWith(color: scheme.onSurfaceVariant),
            ),
            const SizedBox(height: 48),
            if (auth.isDemo) ...[
              FilledButton(
                onPressed: () => (auth as DemoAuthService).enterDemo(),
                child: const Text('Try the demo'),
              ),
              const SizedBox(height: 12),
              Text(
                'Demo mode: no server is connected yet, so you will see '
                'sample groups. Nothing is saved.',
                textAlign: TextAlign.center,
                style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
              ),
            ] else ...[
              if (auth.appleAvailable)
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: scheme.brightness == Brightness.dark
                        ? Colors.white
                        : Colors.black,
                    foregroundColor: scheme.brightness == Brightness.dark
                        ? Colors.black
                        : Colors.white,
                  ),
                  onPressed: _busy ? null : () => _run(auth.signInWithApple),
                  icon: const Icon(Icons.apple),
                  label: const Text('Continue with Apple'),
                ),
              const SizedBox(height: 24),
              Row(
                children: [
                  const Expanded(child: Divider()),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: Text('or', style: text.bodySmall),
                  ),
                  const Expanded(child: Divider()),
                ],
              ),
              const SizedBox(height: 24),
              if (_linkSent)
                Text(
                  'Check your inbox. We sent a sign-in link to ${_email.text}.',
                  style: text.bodyLarge,
                )
              else ...[
                TextField(
                  controller: _email,
                  keyboardType: TextInputType.emailAddress,
                  autofillHints: const [AutofillHints.email],
                  decoration: const InputDecoration(hintText: 'Email address'),
                ),
                const SizedBox(height: 12),
                OutlinedButton(
                  onPressed: _busy
                      ? null
                      : () => _run(() async {
                          await auth.sendMagicLink(_email.text);
                          setState(() => _linkSent = true);
                        }),
                  child: const Text('Email me a sign-in link'),
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }
}

/// App mark: an emerald rounded square with "S" and a small superscript 2.
class SquaredLogo extends StatelessWidget {
  const SquaredLogo({super.key, this.size = 72});
  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: SquaredColors.emerald,
        borderRadius: BorderRadius.circular(size * 0.3),
      ),
      child: Stack(
        children: [
          Center(
            child: Text(
              'S',
              style: TextStyle(
                color: Colors.white,
                fontSize: size * 0.55,
                fontWeight: FontWeight.w800,
                height: 1,
              ),
            ),
          ),
          Positioned(
            top: size * 0.14,
            right: size * 0.16,
            child: Text(
              '2',
              style: TextStyle(
                color: SquaredColors.mint,
                fontSize: size * 0.24,
                fontWeight: FontWeight.w800,
                height: 1,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
