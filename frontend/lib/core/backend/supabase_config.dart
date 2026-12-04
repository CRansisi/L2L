/// Backend configuration, injected at build time:
///   flutter run -d chrome --dart-define-from-file=dart_defines.json
/// Only the public Supabase URL and publishable (anon) key belong here.
/// Never put the service-role key, Gemini key or any other secret in the app.
abstract final class SupabaseConfig {
  static const url = String.fromEnvironment('SUPABASE_URL');
  static const publishableKey =
      String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY');

  static bool get isConfigured =>
      url.isNotEmpty && publishableKey.isNotEmpty && !url.contains('YOUR_');

  /// Set once Supabase.initialize has completed.
  static bool initialized = false;
}
