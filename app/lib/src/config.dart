import 'package:flutter/foundation.dart';

/// Build-time configuration, passed with --dart-define (or
/// --dart-define-from-file=config/dev.json). Nothing secret lives here: the
/// Supabase publishable key (sb_publishable_...) is designed to ship inside
/// apps; row-level security in the database is what protects the data.
class AppConfig {
  const AppConfig._();

  static const supabaseUrl = String.fromEnvironment('SUPABASE_URL');
  static const supabasePublishableKey = String.fromEnvironment(
    'SUPABASE_PUBLISHABLE_KEY',
  );

  /// Host invite links point at: squareup365.com, whose server (website/)
  /// serves `/join/<token>` and the app-link files. iOS (Runner.entitlements)
  /// and Android (build.gradle.kts) must name the same host so links open
  /// the app.
  ///
  /// squareup.pages.dev belongs to a stranger (a gambling site), so it is
  /// never used, even if a build setting asks for it.
  static const inviteHost = _inviteHostSetting == blockedInviteHost
      ? defaultInviteHost
      : _inviteHostSetting;
  static const defaultInviteHost = 'squareup365.com';
  static const blockedInviteHost = 'squareup.pages.dev';
  static const _inviteHostSetting = String.fromEnvironment(
    'INVITE_HOST',
    defaultValue: defaultInviteHost,
  );
  static const inviteBaseUrl = 'https://$inviteHost';

  /// Public pages the App Store and Google Play require: the privacy policy,
  /// the terms, a support page and a web page for deleting an account. They
  /// live in site/ in this repository and are served from [inviteBaseUrl].
  static const privacyPolicyUrl = '$inviteBaseUrl/privacy';
  static const termsUrl = '$inviteBaseUrl/terms';
  static const supportUrl = '$inviteBaseUrl/support';
  static const supportEmail = 'info@squareup365.com';

  /// squareUp365.com, the brand's website (download page and product site).
  /// The app, the store listing and the brand share the one name, squareUp365.
  static const websiteUrl = 'https://squareup365.com';

  /// squareUp365's Apple ID in App Store Connect (App Information › Apple ID).
  /// "Rate squareUp365" on Profile opens the App Store's Write a Review sheet for
  /// this app, so it must be set for that row to work on iPhone. Android
  /// needs no ID: it opens the Google Play listing for this package.
  static const appStoreId = String.fromEnvironment(
    'APP_STORE_ID',
    defaultValue: '6848791455',
  );

  /// Where magic links and OAuth send people back to. Must also be listed in
  /// Supabase > Authentication > URL configuration > Redirect URLs.
  static const authRedirectUrl = String.fromEnvironment(
    'AUTH_REDIRECT_URL',
    defaultValue: 'app.squared://login-callback',
  );

  /// Where the browser version lives: squareup365.com/app/.
  static const webAppPath = '/app/';

  /// The sign-in return address for this build: the deep link on phones,
  /// the browser app's own page on the web (so localhost works in testing).
  static String get redirectUrl =>
      kIsWeb ? '${Uri.base.origin}$webAppPath' : authRedirectUrl;

  /// Google sign-in OAuth clients (Google Cloud project "squareUp"). Client
  /// IDs are public by design; the Web client's secret lives only in Supabase.
  /// The Web ID is what Supabase checks the Google ID token against.
  static const googleWebClientId = String.fromEnvironment(
    'GOOGLE_WEB_CLIENT_ID',
    defaultValue: '670014183051-gidqclsii1ua40rp0r7n8nhtlqpfirrj.apps.googleusercontent.com',
  );
  static const googleIosClientId = String.fromEnvironment(
    'GOOGLE_IOS_CLIENT_ID',
    defaultValue: '670014183051-i3a1algrpue2qtov9aa6kv5olcosv67s.apps.googleusercontent.com',
  );

  /// Without a Supabase project the app runs in demo mode with sample data,
  /// so the design can be tried before any backend exists.
  static bool get hasBackend =>
      supabaseUrl.isNotEmpty && supabasePublishableKey.isNotEmpty;
}
