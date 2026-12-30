import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:sign_in_with_apple/sign_in_with_apple.dart';
import 'package:squared_core/squared_core.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../config.dart';

/// How disconnecting squareUp365 from someone's Apple Account went.
enum AppleDisconnect {
  /// Apple has removed squareUp365 from their account.
  done,

  /// They closed Apple's sheet.
  cancelled,

  /// It couldn't be done here (no Apple sheet on this device, or Apple
  /// refused), so they have to remove squareUp365 in their Apple Account.
  byHand,
}

/// Sign-in state for the app. With no Supabase keys it runs in demo mode,
/// where "signing in" just opens the sample data.
abstract class AuthService extends ChangeNotifier {
  bool get isSignedIn;
  bool get isDemo;
  bool get appleAvailable => true;

  /// Google sign-in: native sheet on iPhone and Android, Google's web
  /// sign-in through Supabase in a browser. Android relies on an Android
  /// OAuth client in Google Cloud for app.squareup.split carrying the SHA-1
  /// of the Play app-signing key (docs/STORE_SUBMISSION.md); without it the
  /// sheet reports an error.
  bool get googleAvailable =>
      kIsWeb ||
      defaultTargetPlatform == TargetPlatform.iOS ||
      defaultTargetPlatform == TargetPlatform.android;

  /// Email of the signed-in account, if known.
  String? get email => null;

  Future<void> signInWithApple();

  /// Native Google sheet; returns quietly if the person cancels it.
  Future<void> signInWithGoogle();

  /// Sends a one-tap sign-in link by email.
  Future<void> sendMagicLink(String email);

  /// Email and password, for accounts made with a password (such as the
  /// App Store and Google Play review account).
  Future<void> signInWithPassword(String email, String password);
  Future<void> signOut();

  /// Signs out this phone and every other device signed in to the account.
  Future<void> signOutEverywhere() => signOut();

  /// How this account signs in, for the Account page ("Apple", "Email link").
  List<String> get signInMethods => const ['Email link'];

  bool get usesApple => signInMethods.contains('Apple');

  /// Removes squareUp365 from the person's Apple Account. Apple requires this
  /// when an account made with Sign in with Apple is deleted. Must run while
  /// still signed in, so before the account goes.
  Future<AppleDisconnect> disconnectApple() async => AppleDisconnect.done;
}

class DemoAuthService extends AuthService {
  bool _signedIn = false;

  @override
  bool get isSignedIn => _signedIn;
  @override
  bool get isDemo => true;
  @override
  String? get email => 'alex@example.com';

  void enterDemo() {
    _signedIn = true;
    notifyListeners();
  }

  @override
  Future<void> signInWithApple() async => enterDemo();
  @override
  Future<void> signInWithGoogle() async => enterDemo();
  @override
  Future<void> sendMagicLink(String email) async => enterDemo();
  @override
  Future<void> signInWithPassword(String email, String password) async =>
      enterDemo();
  @override
  Future<void> signOut() async {
    _signedIn = false;
    notifyListeners();
  }
}

class SupabaseAuthService extends AuthService {
  SupabaseAuthService(this._client) {
    _client.auth.onAuthStateChange.listen(
      (_) => notifyListeners(),
      onError: (_) {}, // No signal while renewing the sign-in.
    );
  }

  final SupabaseClient _client;

  @override
  bool get isSignedIn => _client.auth.currentSession != null;
  @override
  bool get isDemo => false;
  @override
  String? get email => _client.auth.currentUser?.email;

  bool get _isApplePlatform =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.iOS ||
          defaultTargetPlatform == TargetPlatform.macOS);

  @override
  Future<void> signInWithApple() async {
    if (kIsWeb) {
      // Browser: Apple's web page, coming back to this same page.
      await _client.auth.signInWithOAuth(
        OAuthProvider.apple,
        redirectTo: AppConfig.redirectUrl,
      );
      return;
    }
    if (!_isApplePlatform) {
      // Android: Apple's web flow via Supabase, returning through the deep link.
      await _client.auth.signInWithOAuth(
        OAuthProvider.apple,
        redirectTo: AppConfig.authRedirectUrl,
      );
      return;
    }
    // iOS: native sheet. The raw nonce goes to Supabase, its hash to Apple.
    final rawNonce = _randomNonce();
    final hashedNonce = sha256.convert(utf8.encode(rawNonce)).toString();
    final credential = await SignInWithApple.getAppleIDCredential(
      scopes: [
        AppleIDAuthorizationScopes.email,
        AppleIDAuthorizationScopes.fullName,
      ],
      nonce: hashedNonce,
    );
    final idToken = credential.identityToken;
    if (idToken == null) {
      throw const AuthException('Apple did not return an identity token');
    }
    await _client.auth.signInWithIdToken(
      provider: OAuthProvider.apple,
      idToken: idToken,
      nonce: rawNonce,
    );
    // Apple only shares the name on the very first sign-in; save it.
    final name = [
      credential.givenName,
      credential.familyName,
    ].whereType<String>().join(' ').trim();
    if (name.isNotEmpty) {
      await _client
          .from('profiles')
          .update({'display_name': name})
          .eq('id', _client.auth.currentUser!.id);
    }
  }

  Future<void>? _googleReady;

  @override
  Future<void> signInWithGoogle() async {
    if (kIsWeb) {
      await _client.auth.signInWithOAuth(
        OAuthProvider.google,
        redirectTo: AppConfig.redirectUrl,
      );
      return;
    }
    final google = GoogleSignIn.instance;
    _googleReady ??= google.initialize(
      clientId: _isApplePlatform ? AppConfig.googleIosClientId : null,
      serverClientId: AppConfig.googleWebClientId,
    );
    await _googleReady;
    final GoogleSignInAccount account;
    try {
      account = await google.authenticate(
        scopeHint: const ['email', 'profile'],
      );
    } on GoogleSignInException catch (e) {
      if (e.code == GoogleSignInExceptionCode.canceled) return;
      rethrow;
    }
    final idToken = account.authentication.idToken;
    if (idToken == null) {
      throw const AuthException('Google did not return an identity token');
    }
    await _client.auth.signInWithIdToken(
      provider: OAuthProvider.google,
      idToken: idToken,
    );
  }

  @override
  Future<void> sendMagicLink(String email) => _client.auth.signInWithOtp(
    email: email.trim(),
    emailRedirectTo: AppConfig.redirectUrl,
    // New accounts start with the currency of the phone's country.
    data: {
      'settle_currency': currencyForCountry(
        PlatformDispatcher.instance.locale.countryCode,
      ),
    },
  );

  @override
  Future<void> signInWithPassword(String email, String password) =>
      _client.auth.signInWithPassword(email: email.trim(), password: password);

  @override
  Future<void> signOut() => _client.auth.signOut();

  @override
  Future<void> signOutEverywhere() =>
      _client.auth.signOut(scope: SignOutScope.global);

  @override
  List<String> get signInMethods {
    final ids = _client.auth.currentUser?.identities ?? const [];
    final names = {
      for (final i in ids)
        switch (i.provider) {
          'apple' => 'Apple',
          'google' => 'Google',
          'email' => 'Email link',
          final other => other,
        },
    };
    return names.isEmpty ? const ['Email link'] : names.toList();
  }

  @override
  Future<AppleDisconnect> disconnectApple() async {
    if (!_isApplePlatform) return AppleDisconnect.byHand;
    try {
      // Apple only revokes with a fresh one-time code, so its sheet shows
      // once more. The code is used by the server straight away, not kept.
      final credential = await SignInWithApple.getAppleIDCredential(
        scopes: const [],
      );
      final res = await _client.functions.invoke(
        'revoke-apple',
        body: {'code': credential.authorizationCode},
      );
      final data = res.data;
      return data is Map && data['revoked'] == true
          ? AppleDisconnect.done
          : AppleDisconnect.byHand;
    } on SignInWithAppleAuthorizationException catch (e) {
      return e.code == AuthorizationErrorCode.canceled
          ? AppleDisconnect.cancelled
          : AppleDisconnect.byHand;
    } catch (_) {
      // Trouble reaching Apple must not stop someone deleting their account.
      return AppleDisconnect.byHand;
    }
  }

  static String _randomNonce([int length = 32]) {
    const chars =
        '0123456789ABCDEFGHIJKLMNOPQRSTUVXYZabcdefghijklmnopqrstuvwxyz-._';
    final random = Random.secure();
    return List.generate(
      length,
      (_) => chars[random.nextInt(chars.length)],
    ).join();
  }
}
