import 'package:sign_in_with_apple/sign_in_with_apple.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Thrown by the sign-in screen itself when a field is missing or wrong,
/// so the message is already one a person can act on.
class SignInInputError implements Exception {
  const SignInInputError(this.message);
  final String message;
  @override
  String toString() => message;
}

/// A short, plain message for a failed sign-in, or null when the person
/// simply closed the sign-in sheet and nothing needs saying.
String? friendlySignInError(Object e) {
  if (e is SignInInputError) return e.message;
  if (e is SignInWithAppleAuthorizationException) {
    return e.code == AuthorizationErrorCode.canceled
        ? null
        : "Apple sign-in didn't finish. Please try again.";
  }
  if (e is AuthRetryableFetchException) return _offline;
  if (e is AuthException) {
    final code = e.code ?? '';
    final text = e.message.toLowerCase();
    if (code == 'invalid_credentials' ||
        text.contains('invalid login credentials')) {
      return "That email and password don't match. Check them, or use an "
          'email link instead.';
    }
    if (code == 'email_not_confirmed') {
      return 'Please confirm your email first. Check your inbox for our link.';
    }
    if (e.statusCode == '429' ||
        code.startsWith('over_') ||
        text.contains('rate limit')) {
      return 'Too many tries. Please wait a minute and try again.';
    }
    if (code == 'email_address_invalid' ||
        text.contains('email or phone must be set') ||
        text.contains('invalid format')) {
      return 'Please enter a valid email address.';
    }
    if (code == 'provider_disabled' ||
        text.contains('provider is not enabled') ||
        text.contains('unsupported provider')) {
      return "This sign-in option isn't available here yet. Please use your "
          'email instead.';
    }
    if (code == 'signup_disabled' || code == 'user_banned') {
      return "This account can't sign in. Contact info@squareup365.com for "
          'help.';
    }
  }
  final text = '$e'.toLowerCase();
  if (text.contains('socketexception') ||
      text.contains('clientexception') ||
      text.contains('failed host lookup') ||
      text.contains('network')) {
    return _offline;
  }
  return "Something went wrong signing in. Please try again.";
}

const _offline =
    "Can't reach squareUp365. Check your internet connection and "
    'try again.';

/// Checks the email box before anything is sent.
void checkEmail(String email) {
  final v = email.trim();
  if (v.isEmpty) {
    throw const SignInInputError('Please enter your email address.');
  }
  if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(v)) {
    throw const SignInInputError(
      "That doesn't look like an email address. Please check it.",
    );
  }
}
