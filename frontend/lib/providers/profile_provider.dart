import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/utils/local_preferences.dart';
import '../models/user_profile.dart';
import 'backend_providers.dart';
import 'settings_provider.dart';

class ProfileNotifier extends Notifier<UserProfile?> {
  @override
  UserProfile? build() {
    Future.microtask(_restoreAndLoad);
    return null;
  }

  Future<void> _restoreAndLoad() async {
    final local = await LocalPreferences.loadProfile();
    if (local != null && state == null) {
      state = local;
    }
    final repo = ref.read(repositoryProvider);
    if (repo == null || !repo.isSignedIn) {
      return;
    }
    try {
      final (remote, settings) = await repo.fetchProfile();
      // Preserve locally selected photoPath if backend avatar_url is empty.
      final merged = UserProfile(
        name: remote.name.isNotEmpty ? remote.name : (local?.name ?? ''),
        phone: remote.phone.isNotEmpty ? remote.phone : (local?.phone ?? ''),
        photoPath: remote.photoPath ?? local?.photoPath,
        preferredLanguage:
            remote.preferredLanguage ?? local?.preferredLanguage,
        contactsAccess: local?.contactsAccess ?? remote.contactsAccess,
      );
      state = merged;
      await LocalPreferences.saveProfile(merged);
      ref.read(settingsProvider.notifier).setLocal(settings);
    } catch (_) {
      // Offline: keep local profile snapshot.
    }
  }

  void updateProfile(UserProfile profile) {
    state = profile;
    LocalPreferences.saveProfile(profile);
  }

  void clear() {
    state = null;
    LocalPreferences.clearProfile();
  }
}

final profileProvider =
    NotifierProvider<ProfileNotifier, UserProfile?>(ProfileNotifier.new);
