import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../constants/app_languages.dart';
import '../../models/app_settings.dart';
import '../../models/chat_storage_info.dart';
import '../../models/user_profile.dart';

typedef ChatPinEvent = ({
  String messageId,
  DateTime? pinnedAt,
  String? pinnedById,
  String? pinnedByName,
});

typedef ChatPinState = ({
  String? activeMessageId,
  DateTime? activePinnedAt,
  String? activePinnedById,
  String? activePinnedByName,
  List<ChatPinEvent> events,
});

/// Persists client-side settings, profile snapshot, and per-chat cleared state.
abstract final class LocalPreferences {
  static const _settingsKey = 'l2l_settings_v1';
  static const _profileKey = 'l2l_profile_v1';
  static const _clearedCutoffsKey = 'l2l_cleared_cutoffs_v1';
  static const _clearedCategoriesKey = 'l2l_cleared_categories_v1';
  static const _savedContactsKey = 'l2l_saved_contacts_v1';
  static const _contactAvatarsKey = 'l2l_contact_avatars_v1';
  static const _blockedUsersKey = 'l2l_blocked_users_v1';
  static const _clearedItemIdsKey = 'l2l_cleared_item_ids_v1';
  static const _hiddenMessageIdsKey = 'l2l_hidden_message_ids_v1';
  static const _starredIdsKey = 'l2l_starred_ids_v1';
  static const _pinnedMessagesKey = 'l2l_pinned_messages_v1';
  static const _chatLanguagesKey = 'l2l_chat_languages_v1';
  static const _pinnedChatsKey = 'l2l_pinned_chats_v1';
  static const _mutedChatsKey = 'l2l_muted_chats_v1';
  static const _deletedChatsKey = 'l2l_deleted_chats_v1';

  static String _scopedKey(String base, String? userId) =>
      (userId != null && userId.isNotEmpty) ? '${base}_$userId' : base;

  static String _pinnedKey(String? userId) =>
      (userId != null && userId.isNotEmpty)
          ? '${_pinnedMessagesKey}_$userId'
          : _pinnedMessagesKey;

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

  static Future<Map<String, String>> loadContactAvatars(String userId) async {
    final prefs = await _prefs();
    final raw = prefs?.getString('${_contactAvatarsKey}_$userId');
    if (raw == null || raw.isEmpty) {
      return {};
    }
    try {
      final map = jsonDecode(raw) as Map<String, dynamic>;
      return map.map((contactId, val) => MapEntry(contactId, (val as String?) ?? ''));
    } catch (_) {
      return {};
    }
  }

  static Future<void> saveContactAvatar(
    String userId, {
    required String contactUserId,
    required String avatarUrl,
  }) async {
    try {
      final prefs = await _prefs();
      final current = await loadContactAvatars(userId);
      current[contactUserId] = avatarUrl;
      await prefs?.setString('${_contactAvatarsKey}_$userId', jsonEncode(current));
    } catch (_) {
      // Ignore local quota errors; remote profile settings / memory cache still persist.
    }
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

  static Future<Map<String, ChatPinState>> loadPinnedChatStates({
    String? userId,
  }) async {
    final prefs = await _prefs();
    final raw = prefs?.getString(_pinnedKey(userId));
    if (raw == null || raw.isEmpty) {
      return {};
    }
    try {
      final map = jsonDecode(raw) as Map<String, dynamic>;
      return map.map((chatId, value) {
        if (value is Map) {
          final cast = value.cast<String, dynamic>();
          if (cast.containsKey('events') || cast.containsKey('activeMessageId')) {
            final active = cast['activeMessageId'] as String?;
            final activePinnedAt =
                DateTime.tryParse(cast['activePinnedAt'] as String? ?? '');
            final activePinnedById =
                (cast['activePinnedById'] as String?)?.trim();
            final activePinnedByName =
                (cast['activePinnedByName'] as String?)?.trim();
            final rawEvents = (cast['events'] as List?) ?? const [];
            final events = <ChatPinEvent>[];
            for (final item in rawEvents) {
              if (item is Map) {
                final id = (item['messageId'] as String?) ?? '';
                if (id.isNotEmpty) {
                  final byId = (item['pinnedById'] as String?)?.trim();
                  final byName = (item['pinnedByName'] as String?)?.trim();
                  events.add((
                    messageId: id,
                    pinnedAt: DateTime.tryParse(item['pinnedAt'] as String? ?? ''),
                    pinnedById: (byId == null || byId.isEmpty) ? null : byId,
                    pinnedByName:
                        (byName == null || byName.isEmpty) ? null : byName,
                  ));
                }
              }
            }
            return MapEntry(
              chatId,
              (
                activeMessageId:
                    (active == null || active.isEmpty) ? null : active,
                activePinnedAt: activePinnedAt ??
                    (active != null && active.isNotEmpty
                        ? events
                            .where((e) => e.messageId == active)
                            .map((e) => e.pinnedAt)
                            .lastOrNull
                        : null),
                activePinnedById:
                    (activePinnedById == null || activePinnedById.isEmpty)
                        ? null
                        : activePinnedById,
                activePinnedByName: (activePinnedByName == null ||
                        activePinnedByName.isEmpty)
                    ? null
                    : activePinnedByName,
                events: events,
              ),
            );
          }
          final id = (cast['messageId'] as String?) ?? '';
          final at = DateTime.tryParse(cast['pinnedAt'] as String? ?? '');
          return MapEntry(
            chatId,
            (
              activeMessageId: id.isEmpty ? null : id,
              activePinnedAt: id.isEmpty ? null : at,
              activePinnedById: null,
              activePinnedByName: null,
              events: id.isEmpty
                  ? const <ChatPinEvent>[]
                  : [
                      (
                        messageId: id,
                        pinnedAt: at,
                        pinnedById: null,
                        pinnedByName: null,
                      ),
                    ],
            ),
          );
        }
        final legacyId = (value as String?) ?? '';
        return MapEntry(
          chatId,
          (
            activeMessageId: legacyId.isEmpty ? null : legacyId,
            activePinnedAt: null,
            activePinnedById: null,
            activePinnedByName: null,
            events: legacyId.isEmpty
                ? const <ChatPinEvent>[]
                : [
                    (
                      messageId: legacyId,
                      pinnedAt: null,
                      pinnedById: null,
                      pinnedByName: null,
                    ),
                  ],
          ),
        );
      });
    } catch (_) {
      return {};
    }
  }

  static Map<String, dynamic> _encodePinnedChatStates(
    Map<String, ChatPinState> states,
  ) =>
      states.map(
        (k, v) => MapEntry(k, {
          'activeMessageId': v.activeMessageId,
          'activePinnedAt': v.activePinnedAt?.toIso8601String(),
          'activePinnedById': v.activePinnedById,
          'activePinnedByName': v.activePinnedByName,
          'events': [
            for (final e in v.events)
              {
                'messageId': e.messageId,
                'pinnedAt': e.pinnedAt?.toIso8601String(),
                'pinnedById': e.pinnedById,
                'pinnedByName': e.pinnedByName,
              },
          ],
        }),
      );

  static Future<void> savePinnedChatStates(
    Map<String, ChatPinState> states, {
    String? userId,
  }) async {
    final prefs = await _prefs();
    await prefs?.setString(
      _pinnedKey(userId),
      jsonEncode(_encodePinnedChatStates(states)),
    );
  }

  static Future<void> savePinnedMessage(
    String chatId,
    String? messageId, {
    DateTime? pinnedAt,
    String? pinnedById,
    String? pinnedByName,
    String? userId,
  }) async {
    final current = await loadPinnedChatStates(userId: userId);
    final prev = current[chatId];
    final nextEvents = List<ChatPinEvent>.from(prev?.events ?? const []);
    final cleanId =
        (messageId == null || messageId.isEmpty) ? null : messageId;
    final cleanById = (pinnedById ?? userId ?? '').trim();
    final cleanByName = (pinnedByName ?? '').trim();
    final effectivePinnedAt =
        cleanId == null ? null : (pinnedAt ?? DateTime.now().toUtc());
    if (cleanId != null) {
      nextEvents.add((
        messageId: cleanId,
        pinnedAt: effectivePinnedAt,
        pinnedById: cleanById.isEmpty ? null : cleanById,
        pinnedByName: cleanByName.isEmpty ? null : cleanByName,
      ));
    }
    if (cleanId == null && nextEvents.isEmpty) {
      current.remove(chatId);
    } else {
      current[chatId] = (
        activeMessageId: cleanId,
        activePinnedAt: effectivePinnedAt,
        activePinnedById:
            cleanId == null || cleanById.isEmpty ? null : cleanById,
        activePinnedByName:
            cleanId == null || cleanByName.isEmpty ? null : cleanByName,
        events: nextEvents,
      );
    }
    await savePinnedChatStates(current, userId: userId);
  }

  static Future<List<String>> loadPinnedChatIds({String? userId}) async {
    final prefs = await _prefs();
    return prefs?.getStringList(_scopedKey(_pinnedChatsKey, userId)) ??
        const [];
  }

  static Future<void> savePinnedChatIds(
    List<String> ids, {
    String? userId,
  }) async {
    final prefs = await _prefs();
    await prefs?.setStringList(
      _scopedKey(_pinnedChatsKey, userId),
      ids.where((e) => e.isNotEmpty).toList(),
    );
  }

  static Future<Set<String>> loadMutedChatIds({String? userId}) async {
    final prefs = await _prefs();
    final list =
        prefs?.getStringList(_scopedKey(_mutedChatsKey, userId)) ?? const [];
    return list.where((e) => e.isNotEmpty).toSet();
  }

  static Future<void> saveMutedChatIds(
    Set<String> ids, {
    String? userId,
  }) async {
    final prefs = await _prefs();
    await prefs?.setStringList(
      _scopedKey(_mutedChatsKey, userId),
      ids.where((e) => e.isNotEmpty).toList(),
    );
  }

  static Future<Map<String, DateTime>> loadDeletedChatTimestamps({
    String? userId,
  }) async {
    final prefs = await _prefs();
    final raw = prefs?.getString(_scopedKey(_deletedChatsKey, userId));
    if (raw == null || raw.isEmpty) {
      return {};
    }
    try {
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      final out = <String, DateTime>{};
      decoded.forEach((k, v) {
        final dt = DateTime.tryParse('$v');
        if (dt != null) {
          out[k] = dt;
        }
      });
      return out;
    } catch (_) {
      return {};
    }
  }

  static Future<void> saveDeletedChatTimestamps(
    Map<String, DateTime> timestamps, {
    String? userId,
  }) async {
    final prefs = await _prefs();
    await prefs?.setString(
      _scopedKey(_deletedChatsKey, userId),
      jsonEncode(
        timestamps.map((k, v) => MapEntry(k, v.toUtc().toIso8601String())),
      ),
    );
  }
}
