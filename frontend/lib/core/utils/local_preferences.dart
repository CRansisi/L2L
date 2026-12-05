import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../constants/app_languages.dart';
import '../../models/app_settings.dart';
import '../../models/chat_storage_info.dart';
import '../../models/user_profile.dart';

/// Persists client-side settings, profile snapshot, and per-chat cleared state.
abstract final class LocalPreferences {
  static const _settingsKey = 'l2l_settings_v1';
  static const _profileKey = 'l2l_profile_v1';
  static const _clearedCutoffsKey = 'l2l_cleared_cutoffs_v1';
  static const _clearedCategoriesKey = 'l2l_cleared_categories_v1';

  static Future<SharedPreferences?> _prefs() async {
    try {
      return await SharedPreferences.getInstance();
    } catch (_) {
      return null;
    }
  }

  static Future<AppSettings?> loadSettings() async {
    final prefs = await _prefs();
    final raw = prefs?.getString(_settingsKey);
    if (raw == null || raw.isEmpty) {
      return null;
    }
    try {
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      return AppSettings.fromJson(decoded);
    } catch (_) {
      return null;
    }
  }

  static Future<void> saveSettings(AppSettings settings) async {
    final prefs = await _prefs();
    await prefs?.setString(_settingsKey, jsonEncode(settings.toJson()));
  }

  static Future<UserProfile?> loadProfile() async {
    final prefs = await _prefs();
    final raw = prefs?.getString(_profileKey);
    if (raw == null || raw.isEmpty) {
      return null;
    }
    try {
      final map = jsonDecode(raw) as Map<String, dynamic>;
      return UserProfile(
        name: (map['name'] as String?) ?? '',
        phone: (map['phone'] as String?) ?? '',
        photoPath: map['photoPath'] as String?,
        preferredLanguage:
            AppLanguages.byCode(map['languageCode'] as String?),
        contactsAccess: map['contactsAccess'] as bool? ?? false,
      );
    } catch (_) {
      return null;
    }
  }

  static Future<void> saveProfile(UserProfile profile) async {
    final prefs = await _prefs();
    await prefs?.setString(
      _profileKey,
      jsonEncode({
        'name': profile.name,
        'phone': profile.phone,
        'photoPath': profile.photoPath,
        'languageCode': profile.preferredLanguage?.code,
        'contactsAccess': profile.contactsAccess,
      }),
    );
  }

  static Future<void> clearProfile() async {
    final prefs = await _prefs();
    await prefs?.remove(_profileKey);
  }

  static Future<Map<String, int>> loadClearedCutoffs() async {
    final prefs = await _prefs();
    final raw = prefs?.getString(_clearedCutoffsKey);
    if (raw == null || raw.isEmpty) {
      return {};
    }
    try {
      final map = jsonDecode(raw) as Map<String, dynamic>;
      return map.map((k, v) => MapEntry(k, (v as num).toInt()));
    } catch (_) {
      return {};
    }
  }

  static Future<void> saveClearedCutoffs(Map<String, int> cutoffs) async {
    final prefs = await _prefs();
    await prefs?.setString(_clearedCutoffsKey, jsonEncode(cutoffs));
  }

  static Future<Map<String, Set<StorageCategory>>> loadClearedCategories() async {
    final prefs = await _prefs();
    final raw = prefs?.getString(_clearedCategoriesKey);
    if (raw == null || raw.isEmpty) {
      return {};
    }
    try {
      final map = jsonDecode(raw) as Map<String, dynamic>;
      return map.map((chatId, list) {
        final names = (list as List).cast<String>();
        final cats = names
            .map((name) => StorageCategory.values
                .where((c) => c.name == name)
                .firstOrNull)
            .whereType<StorageCategory>()
            .toSet();
        return MapEntry(chatId, cats);
      });
    } catch (_) {
      return {};
    }
  }

  static Future<void> saveClearedCategories(
    Map<String, Set<StorageCategory>> categories,
  ) async {
    final prefs = await _prefs();
    final encoded = categories.map(
      (chatId, set) => MapEntry(chatId, set.map((e) => e.name).toList()),
    );
    await prefs?.setString(_clearedCategoriesKey, jsonEncode(encoded));
  }
}
