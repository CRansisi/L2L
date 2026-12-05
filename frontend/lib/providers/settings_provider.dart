import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/utils/local_preferences.dart';
import '../models/app_settings.dart';
import 'backend_providers.dart';

class SettingsNotifier extends Notifier<AppSettings> {
  bool _loadedLocal = false;

  @override
  AppSettings build() {
    if (!_loadedLocal) {
      _loadedLocal = true;
      Future.microtask(_restoreLocal);
    }
    return const AppSettings();
  }

  Future<void> _restoreLocal() async {
    final saved = await LocalPreferences.loadSettings();
    if (saved != null) {
      state = saved;
    }
  }

  /// Updates state without writing to the backend (used when loading).
  void setLocal(AppSettings settings) {
    state = settings;
    LocalPreferences.saveSettings(settings);
  }

  /// Updates state and persists locally and to the user's profile (best effort).
  void update(AppSettings settings) {
    state = settings;
    LocalPreferences.saveSettings(settings);
    final repo = ref.read(repositoryProvider);
    if (repo != null && repo.isSignedIn) {
      repo.saveSettings(settings).catchError((_) {});
    }
  }
}

final settingsProvider =
    NotifierProvider<SettingsNotifier, AppSettings>(SettingsNotifier.new);
