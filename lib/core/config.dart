/// Build-time configuration. Values come from --dart-define-from-file=env/<env>.json
/// (see env/example.json). Only the public anon key is ever compiled in; the
/// service-role key must never be placed in the app.
class AppConfig {
  AppConfig._();

  static const supabaseUrl = String.fromEnvironment('SUPABASE_URL');
  static const supabaseAnonKey = String.fromEnvironment('SUPABASE_ANON_KEY');
  static const environment = String.fromEnvironment('APP_ENV', defaultValue: 'development');
  static const authRedirect = String.fromEnvironment('AUTH_REDIRECT', defaultValue: 'com.njoomi.family://login-callback');

  static const mediaBucket = 'family-media';

  static bool get isConfigured => supabaseUrl.isNotEmpty && supabaseAnonKey.isNotEmpty;
}
