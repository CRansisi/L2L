import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/backend/supabase_config.dart';
import 'backend_providers.dart';

/// True when a Supabase session already exists, so returning users skip onboarding.
class OnboardingNotifier extends Notifier<bool> {
  @override
  bool build() {
    final repo = ref.read(repositoryProvider);
    return SupabaseConfig.initialized && (repo?.isSignedIn ?? false);
  }

  void complete() => state = true;

  void reset() => state = false;
}

final onboardingProvider =
    NotifierProvider<OnboardingNotifier, bool>(OnboardingNotifier.new);
