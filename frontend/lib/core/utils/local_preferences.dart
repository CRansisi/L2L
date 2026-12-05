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
  static const _savedContactsKey = 'l2l_saved_contacts_v1';
  static const _blockedUsersKey = 'l2l_blocked_users_v1';
  static const _clearedItemIdsKey = 'l2l_cleared_item_ids_v1';
  static const _hiddenMessageIdsKey = 'l2l_hidden_message_ids_v1';
  static const _starredIdsKey = 'l2l_starred_ids_v1';
  static const _chatLanguagesKey = 'l2l_chat_languages_v1';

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

  static Future<Map<String, ({String name, String phone})>> loadSavedContacts(
    String userId,
  ) async {
    final prefs = await _prefs();
    final raw = prefs?.getString('${_savedContactsKey}_$userId');
    if (raw == null || raw.isEmpty) {
      return {};
    }
    try {
      final map = jsonDecode(raw) as Map<String, dynamic>;
      return map.map((contactId, entry) {
        final item = (entry as Map?)?.cast<String, dynamic>() ?? const {};
        return MapEntry(
          contactId,
          (
            name: (item['name'] as String?) ?? '',
            phone: (item['phone'] as String?) ?? '',
          ),
        );
      });
    } catch (_) {
      return {};
    }
  }

  static Future<void> saveSavedContact(
    String userId, {
    required String contactUserId,
    required String name,
    required String phone,
  }) async {
    final prefs = await _prefs();
    final current = await loadSavedContacts(userId);
    current[contactUserId] = (name: name, phone: phone);
    final encoded = current.map(
      (id, val) => MapEntry(id, {'name': val.name, 'phone': val.phone}),
    );
    await prefs?.setString('${_savedContactsKey}_$userId', jsonEncode(encoded));
  }

  static Future<Set<String>> loadBlockedUsers(String userId) async {
    final prefs = await _prefs();
    final raw = prefs?.getString('${_blockedUsersKey}_$userId');
    if (raw == null || raw.isEmpty) {
      return {};
    }
    try {
      return (jsonDecode(raw) as List).cast<String>().toSet();
    } catch (_) {
      return {};
    }
  }

  static Future<void> saveBlockedUsers(
    String userId,
    Set<String> blockedIds,
  ) async {
    final prefs = await _prefs();
    await prefs?.setString(
      '${_blockedUsersKey}_$userId',
      jsonEncode(blockedIds.toList()),
    );
  }

  static Future<Map<String, Set<String>>> loadClearedItemIds() async {
    final prefs = await _prefs();
    final raw = prefs?.getString(_clearedItemIdsKey);
    if (raw == null || raw.isEmpty) {
      return {};
    }
    try {
      final map = jsonDecode(raw) as Map<String, dynamic>;
      return map.map(
        (chatId, list) => MapEntry(chatId, (list as List).cast<String>().toSet()),
      );
    } catch (_) {
      return {};
    }
  }

  static Future<void> saveClearedItemIds(
    Map<String, Set<String>> clearedItems,
  ) async {
    final prefs = await _prefs();
    final encoded = clearedItems.map(
      (chatId, set) => MapEntry(chatId, set.toList()),
    );
    await prefs?.setString(_clearedItemIdsKey, jsonEncode(encoded));
  }

  static Future<Map<String, String>> loadChatLanguages(String userId) async {
    final prefs = await _prefs();
    final raw = prefs?.getString('${_chatLanguagesKey}_$userId');
    if (raw == null || raw.isEmpty) {
      return {};
    }
    try {
      final map = jsonDecode(raw) as Map<String, dynamic>;
      return map.map((k, v) => MapEntry(k, (v as String?) ?? ''));
    } catch (_) {
      return {};
    }
  }

  static Future<void> saveChatLanguage(
    String userId,
    String chatId,
    String? languageCode,
  ) async {
    final prefs = await _prefs();
    final current = await loadChatLanguages(userId);
    if (languageCode == null || languageCode.trim().isEmpty) {
      current.remove(chatId);
    } else {
      current[chatId] = languageCode.trim();
    }
    await prefs?.setString('${_chatLanguagesKey}_$userId', jsonEncode(current));
  }

  static Future<Map<String, Set<String>>> loadHiddenMessageIds() async {
    final prefs = await _prefs();
    final raw = prefs?.getString(_hiddenMessageIdsKey);
    if (raw == null || raw.isEmpty) {
      return {};
    }
    try {
      final map = jsonDecode(raw) as Map<String, dynamic>;
      return map.map(
        (chatId, list) => MapEntry(chatId, (list as List).cast<String>().toSet()),
      );
    } catch (_) {
      return {};
    }
  }

  static Future<void> saveHiddenMessageIds(
    Map<String, Set<String>> hiddenIds,
  ) async {
    final prefs = await _prefs();
    final encoded = hiddenIds.map(
      (chatId, set) => MapEntry(chatId, set.toList()),
    );
    await prefs?.setString(_hiddenMessageIdsKey, jsonEncode(encoded));
  }

  static Future<Set<String>> loadStarredIds() async {
    final prefs = await _prefs();
    final raw = prefs?.getString(_starredIdsKey);
    if (raw == null || raw.isEmpty) {
      return {};
    }
    try {
      return (jsonDecode(raw) as List).cast<String>().toSet();
    } catch (_) {
      return {};
    }
  }

  static Future<void> saveStarredIds(Set<String> ids) async {
    final prefs = await _prefs();
    await prefs?.setString(_starredIdsKey, jsonEncode(ids.toList()));
  }
}
