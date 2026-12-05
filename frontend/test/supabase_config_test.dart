import 'dart:io';

import 'package:bhasha_bridge/core/backend/supabase_config.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  tearDown(() {
    dotenv.clean();
  });

  test('SupabaseConfig safely reports false before dotenv is loaded', () {
    expect(SupabaseConfig.isConfigured, isFalse);
    expect(SupabaseConfig.url, isEmpty);
    expect(SupabaseConfig.publishableKey, isEmpty);
  });

  test('SupabaseConfig reads SUPABASE_URL and SUPABASE_ANON_KEY from dotenv',
      () {
    dotenv.testLoad(
      fileInput: '''
SUPABASE_URL=https://example.supabase.co
SUPABASE_ANON_KEY=sb_publishable_example_key
''',
    );

    expect(SupabaseConfig.url, 'https://example.supabase.co');
    expect(SupabaseConfig.publishableKey, 'sb_publishable_example_key');
    expect(SupabaseConfig.isConfigured, isTrue);
  });

  test('SupabaseConfig rejects placeholder and invalid values', () {
    dotenv.testLoad(
      fileInput: '''
SUPABASE_URL=https://your-project-ref.supabase.co
SUPABASE_ANON_KEY=your-supabase-publishable-or-anon-key
''',
    );
    expect(SupabaseConfig.isConfigured, isFalse);

    dotenv.testLoad(
      fileInput: '''
SUPABASE_URL=not-a-valid-url
SUPABASE_ANON_KEY=sb_publishable_example_key
''',
    );
    expect(SupabaseConfig.isConfigured, isFalse);
  });

  test(
    'Bundled .env asset loads cleanly when present',
    () async {
      await dotenv.load(fileName: '.env');
      expect(SupabaseConfig.isConfigured, isTrue);
      expect(SupabaseConfig.url, startsWith('https://'));
      expect(SupabaseConfig.publishableKey, isNotEmpty);
    },
    skip: !File('.env').existsSync(),
  );
}
