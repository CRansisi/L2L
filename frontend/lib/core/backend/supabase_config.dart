import 'package:flutter_dotenv/flutter_dotenv.dart';

/// Backend configuration loaded from `.env` (via `flutter_dotenv`) or
/// `--dart-define` / `--dart-define-from-file=dart_defines.json`.
/// Only the public Supabase URL and publishable (anon) key belong here.
/// Never put the service-role key, Gemini key or any other secret in the app.
abstract final class SupabaseConfig {
  static const _defineUrl = String.fromEnvironment('SUPABASE_URL');
  static const _definePublishableKey =
      String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY');
  static const _defineAnonKey = String.fromEnvironment('SUPABASE_ANON_KEY');

  static String _envValue(String key) {
    if (!dotenv.isInitialized) {
      return '';
    }
    return (dotenv.maybeGet(key) ?? '').trim();
  }

  static String get url {
    final fromEnv = _envValue('SUPABASE_URL');
    if (fromEnv.isNotEmpty) {
      return fromEnv;
    }
    return _defineUrl.trim();
  }

  static String get publishableKey {
    final fromAnonEnv = _envValue('SUPABASE_ANON_KEY');
    if (fromAnonEnv.isNotEmpty) {
      return fromAnonEnv;
    }
    final fromPubEnv = _envValue('SUPABASE_PUBLISHABLE_KEY');
    if (fromPubEnv.isNotEmpty) {
      return fromPubEnv;
    }
    if (_defineAnonKey.isNotEmpty) {
      return _defineAnonKey.trim();
    }
    return _definePublishableKey.trim();
  }

  static bool get isConfigured {
    final currentUrl = url;
    final currentKey = publishableKey;
    if (currentUrl.isEmpty || currentKey.isEmpty) {
      return false;
    }
    if (currentUrl.contains('YOUR_') ||
        currentUrl.contains('your-project-ref') ||
        currentKey.contains('YOUR_') ||
        currentKey.contains('your-supabase')) {
      return false;
    }
    final uri = Uri.tryParse(currentUrl);
    return uri != null &&
        (uri.scheme == 'https' || uri.scheme == 'http') &&
        uri.host.isNotEmpty;
  }

  /// Set once Supabase.initialize has completed.
  static bool initialized = false;
}
