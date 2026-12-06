import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/backend/supabase_config.dart';
import '../data/l2l_repository.dart';

/// Null when Supabase is not configured (e.g. widget tests).
final repositoryProvider = Provider<L2LRepository?>((ref) {
  if (!SupabaseConfig.initialized) {
    return null;
  }
  return L2LRepository(Supabase.instance.client);
});

/// Signed-in user id, or null. Providers watch this so they reset on login/logout.
final sessionUserIdProvider = StreamProvider<String?>((ref) async* {
  if (!SupabaseConfig.initialized) {
    yield null;
    return;
  }
  final auth = Supabase.instance.client.auth;
  yield auth.currentUser?.id;
  String? last = auth.currentUser?.id;
  await for (final state in auth.onAuthStateChange) {
    final id = state.session?.user.id;
    if (id != last) {
      last = id;
      yield id;
    }
  }
});

/// Holds a group invite token captured before onboarding completes so the user
/// is routed directly to the join confirmation screen once signed in.
final pendingInviteTokenProvider = StateProvider<String?>((ref) => null);
