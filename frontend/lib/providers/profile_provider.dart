import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/user_profile.dart';
import 'backend_providers.dart';
import 'settings_provider.dart';

class ProfileNotifier extends Notifier<UserProfile?> {
  @override
  UserProfile? build() {
    // Restore the profile when the app starts with an existing session.
    final repo = ref.read(repositoryProvider);
    if (repo != null && repo.isSignedIn) {
      Future.microtask(_load);
    }
    return null;
  }

  Future<void> _load() async {
    final repo = ref.read(repositoryProvider);
    if (repo == null || !repo.isSignedIn) {
      return;
    }
    try {
      final (profile, settings) = await repo.fetchProfile();
      state = profile;
      ref.read(settingsProvider.notifier).setLocal(settings);
    } catch (_) {
      // offline: keep whatever we have
    }
  }

  void updateProfile(UserProfile profile) => state = profile;

  void clear() => state = null;
}

final profileProvider =
    NotifierProvider<ProfileNotifier, UserProfile?>(ProfileNotifier.new);
