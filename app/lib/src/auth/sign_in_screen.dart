import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../app_scope.dart';
import '../theme.dart';
import 'auth_errors.dart';
import 'auth_service.dart';

class SignInScreen extends StatefulWidget {
  const SignInScreen({super.key});

  @override
  State<SignInScreen> createState() => _SignInScreenState();
}

class _SignInScreenState extends State<SignInScreen> {
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false;
  bool _linkSent = false;
  bool _usePassword = false;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() action) async {
    setState(() => _busy = true);
    try {
      await action();
    } catch (e) {
      final message = friendlySignInError(e);
      if (mounted && message != null) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              key: const Key('sign-in-error'),
              behavior: SnackBarBehavior.floating,
              content: Text(message),
            ),
          );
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
    // The Android app leads with Google and keeps Apple as a small link at
    // the bottom, for people who joined with Apple on an iPhone. iPhone (App
    // Store guideline 4.8) and the browser show Apple's button first.
    final appleAsLink =
        !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

    return Scaffold(
      body: SafeArea(
        // A phone-width column, also on a wide browser window.
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460),
            child: ListView(
              padding: EdgeInsets.fromLTRB(
                24,
                MediaQuery.sizeOf(context).height > 800 ? 96 : 48,
                24,
                24,
              ),
              children: [
                const Align(
                  alignment: Alignment.centerLeft,
                  child: SquaredLogo(),
                ),
                const SizedBox(height: 28),
                Wordmark(style: text.displaySmall),
                const SizedBox(height: 8),
                Text(
                  'Split costs with friends.\nSimple, with no ads.',
                  style: text.titleMedium?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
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
                    style: text.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ] else ...[
                  if (auth.appleAvailable && !appleAsLink) ...[
                    FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: scheme.brightness == Brightness.dark
                            ? Colors.white
                            : Colors.black,
                        foregroundColor: scheme.brightness == Brightness.dark
                            ? Colors.black
                            : Colors.white,
                      ),
                      onPressed: _busy
                          ? null
                          : () => _run(auth.signInWithApple),
                      icon: const Icon(Icons.apple),
                      label: const Text('Continue with Apple'),
                    ),
                    if (auth.googleAvailable) const SizedBox(height: 12),
                  ],
                  if (auth.googleAvailable)
                    OutlinedButton.icon(
                      onPressed: _busy
                          ? null
                          : () => _run(auth.signInWithGoogle),
                      icon: const _GoogleG(),
                      label: const Text('Continue with Google'),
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
                    RequiredListener(
                      controller: _email,
                      builder: (context, missing) => TextField(
                        controller: _email,
                        keyboardType: TextInputType.emailAddress,
                        autofillHints: const [AutofillHints.email],
                        decoration: requiredDecoration(
                          context,
                          const InputDecoration(hintText: 'Email address'),
                          missing: missing,
                        ),
                      ),
                    ),
                    if (_usePassword) ...[
                      const SizedBox(height: 12),
                      RequiredListener(
                        controller: _password,
                        builder: (context, missing) => TextField(
                          key: const Key('password'),
                          controller: _password,
                          obscureText: true,
                          autofillHints: const [AutofillHints.password],
                          decoration: requiredDecoration(
                            context,
                            const InputDecoration(hintText: 'Password'),
                            missing: missing,
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: 12),
                    OutlinedButton(
                      onPressed: _busy
                          ? null
                          : _usePassword
                          ? () => _run(() {
                              checkEmail(_email.text);
                              if (_password.text.isEmpty) {
                                throw const SignInInputError(
                                  'Please enter your password.',
                                );
                              }
                              return auth.signInWithPassword(
                                _email.text,
                                _password.text,
                              );
                            })
                          : () => _run(() async {
                              checkEmail(_email.text);
                              await auth.sendMagicLink(_email.text);
                              setState(() => _linkSent = true);
                            }),
                      child: Text(
                        _usePassword ? 'Sign in' : 'Email me a sign-in link',
                      ),
                    ),
                    TextButton(
                      key: const Key('toggle-password'),
                      onPressed: _busy
                          ? null
                          : () => setState(() => _usePassword = !_usePassword),
                      child: Text(
                        _usePassword
                            ? 'Email me a link instead'
                            : 'Sign in with a password',
                      ),
                    ),
                  ],
                  if (auth.appleAvailable && appleAsLink) ...[
                    const SizedBox(height: 24),
                    TextButton(
                      key: const Key('apple-link'),
                      style: TextButton.styleFrom(
                        foregroundColor: scheme.onSurfaceVariant,
                        textStyle: text.bodySmall,
                      ),
                      onPressed: _busy
                          ? null
                          : () => _run(auth.signInWithApple),
                      child: const Text(
                        'Used Apple before? Sign in with Apple',
                        textAlign: TextAlign.center,
                      ),
                    ),
                  ],
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Google's "G" mark in its four brand colours, drawn so no image asset is
/// needed.
class _GoogleG extends StatelessWidget {
  const _GoogleG();

  @override
  Widget build(BuildContext context) => Semantics(
    excludeSemantics: true,
    child: CustomPaint(size: const Size.square(18), painter: _GooglePainter()),
  );
}

class _GooglePainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width;
    final stroke = s * 0.2;
    final rect = Rect.fromLTWH(stroke / 2, stroke / 2, s - stroke, s - stroke);
    Paint arc(Color c) => Paint()
      ..color = c
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke;
    const deg = 3.1415926535 / 180;
    canvas.drawArc(
      rect,
      -40 * deg,
      -90 * deg,
      false,
      arc(const Color(0xFFEA4335)),
    );
    canvas.drawArc(
      rect,
      -130 * deg,
      -90 * deg,
      false,
      arc(const Color(0xFFFBBC05)),
    );
    canvas.drawArc(
      rect,
      140 * deg,
      -95 * deg,
      false,
      arc(const Color(0xFF34A853)),
    );
    canvas.drawArc(
      rect,
      45 * deg,
      -45 * deg,
      false,
      arc(const Color(0xFF4285F4)),
    );
    canvas.drawRect(
      Rect.fromLTWH(s / 2, s / 2 - stroke / 2, s / 2, stroke),
      Paint()..color = const Color(0xFF4285F4),
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// App icon ("Settled"): a white U with a mint square dropping into it, on
/// deep green. Drawn in code so it stays sharp at any size.
class SquaredLogo extends StatelessWidget {
  const SquaredLogo({super.key, this.size = 72});
  final double size;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'squareUp365 logo',
      child: CustomPaint(size: Size.square(size), painter: _LogoPainter()),
    );
  }
}

class _LogoPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    // Geometry from the brand SVG (viewBox 0 0 100 100).
    canvas.scale(size.width / 100);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(0, 0, 100, 100),
        const Radius.circular(23),
      ),
      Paint()..color = SquaredColors.emeraldDeep,
    );
    final u = Path()
      ..moveTo(30, 28)
      ..lineTo(30, 52)
      ..arcToPoint(
        const Offset(70, 52),
        radius: const Radius.circular(20),
        clockwise: false,
      )
      ..lineTo(70, 28);
    canvas.drawPath(
      u,
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 11
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(42, 37, 16, 16),
        const Radius.circular(3.5),
      ),
      Paint()..color = const Color(0xFF6EE7B7),
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
