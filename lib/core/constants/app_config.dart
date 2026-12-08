/// Build-time configuration, supplied with `--dart-define`. Nothing secret belongs here: the
/// Supabase anon key is public by design (row-level security protects the data).
abstract final class AppConfig {
  static const String apiBaseUrl = String.fromEnvironment('LIFECACHE_API_URL');
  static const String supabaseUrl = String.fromEnvironment('SUPABASE_URL');
  static const String supabaseAnonKey = String.fromEnvironment('SUPABASE_ANON_KEY');

  /// Days of history read the first time a source is connected.
  static const int initialLookbackDays = 14;
}
