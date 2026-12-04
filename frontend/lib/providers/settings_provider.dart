import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/app_settings.dart';
import 'backend_providers.dart';

class SettingsNotifier extends Notifier<AppSettings> {
  @override
  AppSettings build() => const AppSettings();

  /// Updates state without writing to the backend (used when loading).
  void setLocal(AppSettings settings) => state = settings;

  /// Updates state and persists to the user's profile (best effort).
  void update(AppSettings settings) {
    state = settings;
    final repo = ref.read(repositoryProvider);
    if (repo != null && repo.isSignedIn) {
      repo.saveSettings(settings).catchError((_) {});
    }
  }
}

final settingsProvider =
    NotifierProvider<SettingsNotifier, AppSettings>(SettingsNotifier.new);
