/// Public build-time settings (SDS 7.3). Passed with
/// `flutter run --dart-define-from-file=env/dev.json`. Only the public URL and anon key: no secrets.
///
/// When they are missing (CI, widget tests, a quick prototype demo) the app runs in **demo mode** with
/// the prototype's sample data, so it always starts.
class AppConfig {
  static const supabaseUrl = String.fromEnvironment('SUPABASE_URL');
  static const supabaseAnonKey = String.fromEnvironment('SUPABASE_ANON_KEY');

  static bool get isConfigured => supabaseUrl.isNotEmpty && supabaseAnonKey.isNotEmpty;
}
