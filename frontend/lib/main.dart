import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'app.dart';
import 'core/backend/supabase_config.dart';
import 'core/utils/system_notification_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SystemNotificationService.instance.initialize();
  String? envLoadError;
  try {
    await dotenv.load(fileName: '.env');
  } catch (error, stackTrace) {
    envLoadError = error.toString();
    debugPrint('Failed to load .env: $error\n$stackTrace');
  }

  if (!SupabaseConfig.isConfigured) {
    runApp(_MissingConfigApp(details: envLoadError));
    return;
  }

  try {
    await Supabase.initialize(
      url: SupabaseConfig.url,
      publishableKey: SupabaseConfig.publishableKey,
    );
    SupabaseConfig.initialized = true;
  } catch (error, stackTrace) {
    debugPrint('Supabase initialization failed: $error\n$stackTrace');
    runApp(_InitializationErrorApp(errorMessage: error.toString()));
    return;
  }

  runApp(const ProviderScope(child: Link2LankaApp()));
}

class _MissingConfigApp extends StatelessWidget {
  const _MissingConfigApp({this.details});

  final String? details;

  @override
  Widget build(BuildContext context) {
    final extra = details == null ? '' : '\n\nDetails: $details';
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      home: Scaffold(
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text(
              'Link2Lanka is not configured.\n\n'
              'Copy frontend/.env.example to frontend/.env and fill in '
              'SUPABASE_URL and SUPABASE_ANON_KEY '
              '(or pass --dart-define-from-file=dart_defines.json).$extra',
              textAlign: TextAlign.center,
            ),
          ),
        ),
      ),
    );
  }
}

class _InitializationErrorApp extends StatelessWidget {
  const _InitializationErrorApp({required this.errorMessage});

  final String errorMessage;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      home: Scaffold(
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text(
              'Unable to initialize Supabase.\n\n$errorMessage',
              textAlign: TextAlign.center,
            ),
          ),
        ),
      ),
    );
  }
}
