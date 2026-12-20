import 'package:flutter_test/flutter_test.dart';
import 'package:squared/src/auth/auth_errors.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  test('raw Supabase errors become plain messages', () {
    expect(
      friendlySignInError(
        const AuthApiException(
          'One of email or phone must be set',
          statusCode: '400',
          code: 'validation_failed',
        ),
      ),
      'Please enter a valid email address.',
    );
    expect(
      friendlySignInError(
        const AuthApiException(
          'Invalid login credentials',
          statusCode: '400',
          code: 'invalid_credentials',
        ),
      ),
      contains("don't match"),
    );
    expect(
      friendlySignInError(
        const AuthApiException(
          'email rate limit exceeded',
          statusCode: '429',
          code: 'over_email_send_rate_limit',
        ),
      ),
      contains('Too many tries'),
    );
    expect(
      friendlySignInError(Exception('boom')),
      'Something went wrong signing in. Please try again.',
    );
  });

  test('the email box is checked before anything is sent', () {
    expect(
      () => checkEmail('  '),
      throwsA(
        isA<SignInInputError>().having(
          (e) => e.message,
          'message',
          'Please enter your email address.',
        ),
      ),
    );
    expect(() => checkEmail('naeem'), throwsA(isA<SignInInputError>()));
    checkEmail(' someone@example.com ');
  });
}
