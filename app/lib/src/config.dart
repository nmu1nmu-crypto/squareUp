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

  /// Web address invite links point at. A small page there opens the app
  /// (or the store). Free Cloudflare Pages site until squareUp has a domain.
  static const inviteBaseUrl = String.fromEnvironment(
    'INVITE_BASE_URL',
    defaultValue: 'https://squareup.pages.dev',
  );

  /// Where magic links and OAuth send people back to. Must also be listed in
  /// Supabase > Authentication > URL configuration > Redirect URLs.
  static const authRedirectUrl = String.fromEnvironment(
    'AUTH_REDIRECT_URL',
    defaultValue: 'app.squared://login-callback',
  );

  /// Without a Supabase project the app runs in demo mode with sample data,
  /// so the design can be tried before any backend exists.
  static bool get hasBackend =>
      supabaseUrl.isNotEmpty && supabasePublishableKey.isNotEmpty;
}
