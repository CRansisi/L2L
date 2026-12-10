import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/constants/app_languages.dart';
import '../core/utils/device_contacts_service.dart';
import '../core/utils/e2ee_service.dart';
import '../core/utils/local_preferences.dart';
import '../models/app_settings.dart';
import '../models/chat.dart';
import '../models/chat_storage_info.dart';
import '../models/contact.dart';
import '../models/image_translation.dart';
import '../models/message.dart';
import '../models/user_profile.dart';
import '../models/voice_snippet.dart';

class GroupMember {
  const GroupMember({
    required this.userId,
    required this.name,
    required this.role,
    this.phone,
    this.avatarUrl,
    this.preferredLanguage,
  });

  final String userId;
  final String name;
  final String role;
  final String? phone;
  final String? avatarUrl;
  final String? preferredLanguage;
}

class ConversationDetails {
  const ConversationDetails({
    required this.id,
    required this.isGroup,
    required this.name,
    this.description,
    this.avatarUrl,
  });

  final String id;
  final bool isGroup;
  final String name;
  final String? description;
  final String? avatarUrl;
}

class DirectContactInfo {
  const DirectContactInfo({
    required this.conversationId,
    required this.userId,
    required this.name,
    required this.profileName,
    this.phone,
    this.profilePhone,
    this.avatarUrl,
    this.preferredLanguage,
    this.customName,
    this.customPhone,
    this.blockedByMe = false,
    this.blockedByOther = false,
  });

  final String conversationId;
  final String userId;
  final String name;
  final String profileName;
  final String? phone;
  final String? profilePhone;
  final String? avatarUrl;
  final String? preferredLanguage;
  final String? customName;
  final String? customPhone;
  final bool blockedByMe;
  final bool blockedByOther;

  bool get isBlocked => blockedByMe || blockedByOther;
}

class CommonGroup {
  const CommonGroup({
    required this.id,
    required this.name,
    this.avatarUrl,
    this.memberCount = 0,
    this.memberNames,
  });

  final String id;
  final String name;
  final String? avatarUrl;
  final int memberCount;
  final String? memberNames;
}

class DirectBlockStatus {
  const DirectBlockStatus({
    this.otherUserId,
    this.blockedByMe = false,
    this.blockedByOther = false,
  });

  final String? otherUserId;
  final bool blockedByMe;
  final bool blockedByOther;

  bool get isBlocked => blockedByMe || blockedByOther;
}

class ChatLinkItem {
  const ChatLinkItem({
    required this.messageId,
    required this.url,
    required this.messageText,
    this.createdAt,
  });

  final String messageId;
  final String url;
  final String messageText;
  final DateTime? createdAt;
}

class GroupInviteLink {
  const GroupInviteLink({
    required this.token,
    this.createdAt,
    this.expiresAt,
  });

  final String token;
  final DateTime? createdAt;
  final DateTime? expiresAt;
}

class GroupInvitePreview {
  const GroupInvitePreview({
    required this.conversationId,
    required this.name,
    required this.memberCount,
    required this.isMember,
    this.description,
    this.avatarUrl,
    this.expiresAt,
    this.memberPreviews = const [],
  });

  final String conversationId;
  final String name;
  final int memberCount;
  final bool isMember;
  final String? description;
  final String? avatarUrl;
  final DateTime? expiresAt;
  final List<({String userId, String name, String? avatarUrl})> memberPreviews;
}

/// All Supabase access lives here so screens and providers stay backend-agnostic.
class L2LRepository {
  L2LRepository(this._client);

  final SupabaseClient _client;
  final Map<String, Map<String, String>> _contactAvatarOverridesCache = {};

  String? get userId => _client.auth.currentUser?.id;
  bool get isSignedIn => _client.auth.currentSession != null;

  // ------------------------------------------------------------------ auth

  Future<void> sendOtp({
    required String phone,
    required String name,
    required String languageCode,
  }) {
    return _client.auth.signInWithOtp(
      phone: phone,
      data: {'display_name': name, 'preferred_language': languageCode},
    );
  }

  Future<void> verifyOtp({required String phone, required String code}) async {
    await _client.auth.verifyOTP(
      phone: phone,
      token: code,
      type: OtpType.sms,
    );
  }

  /// Sends a real Email OTP via Supabase Auth (`signInWithOtp`) after verifying
  /// that [phone] is not already owned by a different email account.
  Future<void> sendEmailOtp({
    required String email,
    required String name,
    required String phone,
    required String languageCode,
  }) async {
    final normalizedEmail = email.trim().toLowerCase();
    final availability = await _client.rpc(
      'check_phone_email_availability',
      params: {'p_phone': phone, 'p_email': normalizedEmail},
    );
    if (availability == 'phone_taken') {
      throw const AuthException(
        'This phone number is already registered with another account. Use the original email for this number.',
      );
    }
    await _client.auth.signInWithOtp(
      email: normalizedEmail,
      shouldCreateUser: true,
      data: {
        'display_name': name,
        'phone': phone,
        'preferred_language': languageCode,
      },
    );
  }

  /// Verifies the 6-digit Email OTP code and establishes a persistent Supabase session.
  Future<void> verifyEmailOtp({
    required String email,
    required String code,
  }) async {
    await _client.auth.verifyOTP(
      email: email.trim().toLowerCase(),
      token: code.trim(),
      type: OtpType.email,
    );
  }

  /// Temporary OTP-bypass login: authenticates via the `dev-login` Edge Function
  /// using name, phone number, and preferred language, establishing a real
  /// Supabase session so RLS, Realtime, and Edge Functions work normally.
  Future<void> devLogin({
    required String phone,
    required String name,
    required String languageCode,
  }) async {
    final res = await _client.functions.invoke('dev-login', body: {
      'phone': phone,
      'name': name,
      'preferred_language': languageCode,
    });
    final data = res.data as Map<String, dynamic>?;
    final refreshToken = data?['refresh_token'] as String?;
    if (refreshToken == null || refreshToken.isEmpty) {
      throw Exception('Missing session from dev-login');
    }
    await _client.auth.setSession(refreshToken);
    _myProfileRow = null;
  }

  Future<void> signOut() => _client.auth.signOut();

  // --------------------------------------------------------------- profile

  Map<String, dynamic>? _myProfileRow;

  Future<Map<String, dynamic>> _myProfile({bool refresh = false}) async {
    if (!refresh && _myProfileRow != null) {
      return _myProfileRow!;
    }
    final row = await _client
        .from('profiles')
        .select()
        .eq('id', userId!)
        .single();
    _myProfileRow = row;
    return row;
  }

  Future<(UserProfile, AppSettings)> fetchProfile() async {
    final row = await _myProfile(refresh: true);
    final privacy = (row['privacy_settings'] as Map?)?.cast<String, dynamic>() ??
        const <String, dynamic>{};
    return (
      UserProfile(
        name: (row['display_name'] as String?) ?? '',
        phone: (row['phone'] as String?) ?? '',
        photoPath: row['avatar_url'] as String?,
        preferredLanguage:
            AppLanguages.byCode(row['preferred_language'] as String?),
      ),
      AppSettings.fromJson(
        privacy,
        preferredStyle: row['preferred_translation_style'] as String?,
      ),
    );
  }

  /// Uploads a profile avatar to the public `avatars` Storage bucket and returns
  /// its short public URL (preventing multi-hundred-KB base64 strings in Postgres).
  Future<String?> uploadAvatar({
    required Uint8List bytes,
    String mimeType = 'image/jpeg',
  }) async {
    final uid = userId;
    if (uid == null) return null;
    final ext = mimeType.toLowerCase().contains('png') ? 'png' : 'jpg';
    final path = '$uid/avatar_${DateTime.now().millisecondsSinceEpoch}.$ext';
    await _client.storage.from('avatars').uploadBinary(
          path,
          bytes,
          fileOptions: FileOptions(contentType: mimeType, upsert: true),
        );
    return _client.storage.from('avatars').getPublicUrl(path);
  }

  /// Converts any inline `data:image/...;base64,...` avatar string into a short
  /// public URL in the `avatars` Storage bucket so giant base64 strings never
  /// bloat Postgres rows or burn Supabase Free Tier egress.
  Future<String?> _normalizeAvatarForStorage(String? avatarUrl) async {
    if (avatarUrl == null || avatarUrl.trim().isEmpty) return avatarUrl;
    final trimmed = avatarUrl.trim();
    if (!trimmed.startsWith('data:image/')) return trimmed;
    final comma = trimmed.indexOf(',');
    final semi = trimmed.indexOf(';');
    if (comma <= 0 || semi <= 5 || semi > comma) return null;
    try {
      final mime = trimmed.substring(5, semi);
      final bytes = base64Decode(trimmed.substring(comma + 1));
      final uploaded = await uploadAvatar(bytes: bytes, mimeType: mime);
      return uploaded;
    } catch (_) {
      return null;
    }
  }

  Future<void> updateProfile({
    required String name,
    required String? languageCode,
    String? phone,
    String? avatarUrl,
    bool updateAvatar = false,
  }) async {
    final safeAvatar =
        updateAvatar ? await _normalizeAvatarForStorage(avatarUrl) : avatarUrl;
    await _client.from('profiles').update({
      'display_name': name,
      if (languageCode != null) 'preferred_language': languageCode,
      if (phone != null) 'phone': phone,
      if (updateAvatar) 'avatar_url': safeAvatar,
    }).eq('id', userId!);
    _myProfileRow = null;
  }

  /// Updates the signed-in user's phone number in Supabase and optionally records
  /// whether they chose to share their new number with contacts.
  Future<void> changePhoneNumber({
    required String newPhoneE164,
    required bool shareWithContacts,
  }) async {
    final uid = userId;
    if (uid == null) {
      throw Exception('Not signed in');
    }
    final row = await _myProfile(refresh: true);
    final oldPhone = ((row['phone'] as String?) ?? '').trim();
    final displayName = ((row['display_name'] as String?) ?? '').trim();
    final privacy = Map<String, dynamic>.from(
      (row['privacy_settings'] as Map?)?.cast<String, dynamic>() ??
          const <String, dynamic>{},
    );
    privacy['share_new_number'] = shareWithContacts;
    if (shareWithContacts) {
      privacy['phone_change_notice'] = <String, dynamic>{
        'old_phone': oldPhone,
        'new_phone': newPhoneE164,
        'changed_at': DateTime.now().toUtc().toIso8601String(),
        'actor_name': displayName,
      };
    } else {
      privacy.remove('phone_change_notice');
    }
    final updatedProfile = await _client
        .from('profiles')
        .update({
          'phone': newPhoneE164,
          'privacy_settings': privacy,
        })
        .eq('id', uid)
        .select('updated_at')
        .single();
    if (shareWithContacts) {
      final serverUpdatedAt =
          (updatedProfile['updated_at'] as String?)?.trim() ?? '';
      if (serverUpdatedAt.isNotEmpty) {
        final notice = Map<String, dynamic>.from(
          privacy['phone_change_notice'] as Map<String, dynamic>,
        );
        notice['changed_at'] = serverUpdatedAt;
        privacy['phone_change_notice'] = notice;
        try {
          await _client
              .from('profiles')
              .update({'privacy_settings': privacy})
              .eq('id', uid);
        } catch (_) {}
      }
    }
    try {
      await _client.auth.updateUser(
        UserAttributes(data: {'phone': newPhoneE164}),
      );
    } catch (_) {
      // Metadata sync is best-effort; profiles.phone is authoritative.
    }
    _myProfileRow = null;

    if (!shareWithContacts) {
      return;
    }
  }

  Future<void> saveSettings(AppSettings settings) async {
    final row = await _myProfile();
    final privacy = {
      ...((row['privacy_settings'] as Map?)?.cast<String, dynamic>() ??
          const <String, dynamic>{}),
      ...settings.toJson(),
    };
    await _client.from('profiles').update({
      'privacy_settings': privacy,
      'preferred_translation_style': settings.translationStyle.apiValue,
    }).eq('id', userId!);
    _myProfileRow = null;
  }

  // -------------------------------------------------------------- storage

  Future<int> latestMessageSequence(String conversationId) async {
    final rows = await _client
        .from('messages')
        .select('conversation_sequence')
        .eq('conversation_id', conversationId)
        .order('conversation_sequence', ascending: false)
        .limit(1) as List;
    if (rows.isEmpty) {
      return 0;
    }
    return ((rows.first as Map<String, dynamic>)['conversation_sequence'] as num?)
            ?.toInt() ??
        0;
  }

  Future<ChatStorageInfo> fetchChatStorage(
    Chat chat, {
    int clearedUpToSequence = 0,
    Set<StorageCategory> clearedCategories = const {},
    Set<String> clearedItemIds = const {},
  }) async {
    var query = _client
        .from('messages')
        .select(
          'id, original_text, conversation_sequence, created_at, deleted_at, '
          'message_translations(translated_text), '
          'message_attachments(id, storage_path, file_name, mime_type, file_size, created_at)',
        )
        .eq('conversation_id', chat.id)
        .isFilter('deleted_at', null);
    if (clearedUpToSequence > 0) {
      query = query.gt('conversation_sequence', clearedUpToSequence);
    }
    final rows =
        await query.order('conversation_sequence', ascending: false) as List;

    var msgCount = 0;
    var msgBytes = 0;
    var imgCount = 0;
    var imgBytes = 0;
    var vidCount = 0;
    var vidBytes = 0;
    var docCount = 0;
    var docBytes = 0;
    var voiceCount = 0;
    var voiceBytes = 0;
    final items = <ChatStorageItem>[];

    final clearMessages = clearedCategories.contains(StorageCategory.messages);
    for (final dynamic r in rows) {
      final row = r as Map<String, dynamic>;
      final original = (row['original_text'] as String?) ?? '';
      if (original.startsWith(Message.phoneChangeMarkerPrefix)) {
        continue;
      }
      final msgCreatedAt = DateTime.tryParse(row['created_at'] as String? ?? '');
      final translations = (row['message_translations'] as List?)
              ?.cast<Map<String, dynamic>>() ??
          const [];
      var textBytes = utf8.encode(original).length + 64;
      for (final tr in translations) {
        final trText = (tr['translated_text'] as String?) ?? '';
        if (trText.isNotEmpty) {
          textBytes += utf8.encode(trText).length;
        }
      }
      if (!clearMessages) {
        msgCount += 1;
        msgBytes += textBytes;
        items.add(
          ChatStorageItem(
            id: row['id'] as String,
            category: StorageCategory.messages,
            title: original.length > 60
                ? '${original.substring(0, 60)}…'
                : original,
            bytes: textBytes,
            createdAt: msgCreatedAt,
          ),
        );
      }

      final attachments = (row['message_attachments'] as List?)
              ?.cast<Map<String, dynamic>>() ??
          const [];
      for (final att in attachments) {
        final attId = att['id'] as String;
        if (clearedItemIds.contains(attId)) {
          continue;
        }
        final mime = ((att['mime_type'] as String?) ?? '').toLowerCase();
        final fileName = (att['file_name'] as String?) ?? 'Attachment';
        final storagePath = att['storage_path'] as String?;
        final createdAt =
            DateTime.tryParse(att['created_at'] as String? ?? '') ??
                msgCreatedAt;
        final size = (att['file_size'] as num?)?.toInt() ?? 0;
        final category = _categoryForMime(mime);
        if (clearedCategories.contains(category)) {
          continue;
        }
        String? resolvedUrl;
        if ((category == StorageCategory.images ||
                category == StorageCategory.voice) &&
            storagePath != null &&
            storagePath.isNotEmpty) {
          resolvedUrl = await _resolveAttachmentUrl(storagePath);
        }
        items.add(
          ChatStorageItem(
            id: attId,
            category: category,
            title: fileName,
            bytes: size,
            subtitle: mime,
            storagePath: storagePath,
            imageUrl: category == StorageCategory.images ? resolvedUrl : null,
            mediaUrl: resolvedUrl,
            createdAt: createdAt,
          ),
        );
        switch (category) {
          case StorageCategory.images:
            imgCount += 1;
            imgBytes += size;
          case StorageCategory.videos:
            vidCount += 1;
            vidBytes += size;
          case StorageCategory.voice:
            voiceCount += 1;
            voiceBytes += size;
          case StorageCategory.documents:
          case StorageCategory.messages:
            docCount += 1;
            docBytes += size;
        }
      }
    }

    return ChatStorageInfo(
      chatId: chat.id,
      chatName: chat.name,
      photoPath: chat.photoPath,
      isGroup: chat.isGroup,
      messageCount: msgCount,
      messageBytes: msgBytes,
      imageCount: imgCount,
      imageBytes: imgBytes,
      videoCount: vidCount,
      videoBytes: vidBytes,
      documentCount: docCount,
      documentBytes: docBytes,
      voiceCount: voiceCount,
      voiceBytes: voiceBytes,
      items: items,
    );
  }

  static final _linkPattern = RegExp(
    r'((?:https?:\/\/|www\.)[^\s<>()]+)',
    caseSensitive: false,
  );

  Future<List<ChatLinkItem>> fetchChatLinks(
    String conversationId, {
    int clearedUpToSequence = 0,
    bool hideMessages = false,
  }) async {
    if (hideMessages) {
      return const [];
    }
    var query = _client
        .from('messages')
        .select('id, original_text, created_at, conversation_sequence, deleted_at')
        .eq('conversation_id', conversationId)
        .isFilter('deleted_at', null);
    if (clearedUpToSequence > 0) {
      query = query.gt('conversation_sequence', clearedUpToSequence);
    }
    final rows =
        await query.order('conversation_sequence', ascending: false) as List;
    final links = <ChatLinkItem>[];
    for (final dynamic r in rows) {
      final row = r as Map<String, dynamic>;
      final text = (row['original_text'] as String?) ?? '';
      if (text.isEmpty) {
        continue;
      }
      final createdAt = DateTime.tryParse(row['created_at'] as String? ?? '');
      for (final match in _linkPattern.allMatches(text)) {
        final rawUrl = match.group(1);
        if (rawUrl != null && rawUrl.isNotEmpty) {
          links.add(
            ChatLinkItem(
              messageId: row['id'] as String,
              url: rawUrl,
              messageText: text,
              createdAt: createdAt,
            ),
          );
        }
      }
    }
    return links;
  }

  final Map<String, ({String url, DateTime expiresAt})> _signedUrlCache = {};
  String? _e2eeKeyPublishedForUser;

  /// Ensures this device's X25519 public key is published to `profiles.e2ee_public_key`.
  /// Private keys never leave the device.
  Future<void> ensureE2eePublicKey() async {
    final uid = userId;
    if (uid == null || _e2eeKeyPublishedForUser == uid) return;
    try {
      final pubKey = await E2eeService.instance.ensurePublicKey(uid);
      await _client
          .from('profiles')
          .update({'e2ee_public_key': pubKey}).eq('id', uid);
      _e2eeKeyPublishedForUser = uid;
    } catch (_) {
      // Best-effort; will retry on next load/send.
    }
  }

  /// Calls the stateless, zero-retention `translate-ephemeral` Edge Function for
  /// a locally decrypted E2EE message and caches the result on-device only.
  Future<({String text, String lang, bool ambiguous})?> _translateEphemeral({
    required String messageId,
    required String plaintext,
    required String targetLanguage,
    required String translationStyle,
  }) async {
    final cacheKey = '${messageId}_${targetLanguage}_$translationStyle';
    final cached = await E2eeService.instance.getCachedTranslation(cacheKey);
    if (cached != null) return cached;
    try {
      final res = await _client.functions.invoke(
        'translate-ephemeral',
        body: {
          'text': plaintext,
          'target_language': targetLanguage,
          'translation_style': translationStyle,
        },
      );
      final data = res.data;
      if (data is Map) {
        final translated = (data['translated_text'] as String?)?.trim() ?? '';
        final detected = (data['detected_language'] as String?)?.trim() ?? '';
        final ambiguous = data['ambiguity_detected'] == true;
        if (translated.isNotEmpty) {
          await E2eeService.instance.saveCachedTranslation(
            cacheKey,
            translatedText: translated,
            detectedLang: detected,
            ambiguous: ambiguous,
          );
          return (text: translated, lang: detected, ambiguous: ambiguous);
        }
      }
    } catch (_) {}
    return null;
  }

  Future<String?> _resolveAttachmentUrl(String storagePath) async {
    final trimmed = storagePath.trim();
    if (trimmed.isEmpty) {
      return null;
    }
    if (trimmed.startsWith('http://') ||
        trimmed.startsWith('https://') ||
        trimmed.startsWith('data:')) {
      return trimmed;
    }
    final cached = _signedUrlCache[trimmed];
    if (cached != null && DateTime.now().isBefore(cached.expiresAt)) {
      return cached.url;
    }
    try {
      final url = await _client.storage
          .from('attachments')
          .createSignedUrl(trimmed, 3600);
      _signedUrlCache[trimmed] = (
        url: url,
        expiresAt: DateTime.now().add(const Duration(minutes: 50)),
      );
      return url;
    } catch (_) {
      return null;
    }
  }

  static StorageCategory _categoryForMime(String mime) {
    if (mime.startsWith('image/')) {
      return StorageCategory.images;
    }
    if (mime.startsWith('video/')) {
      return StorageCategory.videos;
    }
    if (mime.startsWith('audio/')) {
      return StorageCategory.voice;
    }
    return StorageCategory.documents;
  }

  // ------------------------------------------------------- conversations

  Future<Map<String, ({String name, String phone})>> _savedContactsMap() async {
    final uid = userId;
    if (uid == null) {
      return const {};
    }
    final result = <String, ({String name, String phone})>{};
    try {
      final local = await LocalPreferences.loadSavedContacts(uid);
      result.addAll(local);
    } catch (_) {}
    try {
      final me = await _myProfile();
      final privacy =
          (me['privacy_settings'] as Map?)?.cast<String, dynamic>() ??
              const <String, dynamic>{};
      final saved =
          (privacy['saved_contacts'] as Map?)?.cast<String, dynamic>() ??
              const <String, dynamic>{};
      saved.forEach((contactId, raw) {
        final entry = (raw as Map?)?.cast<String, dynamic>();
        if (entry != null) {
          final name = ((entry['name'] as String?) ?? '').trim();
          final phone = ((entry['phone'] as String?) ?? '').trim();
          if (name.isNotEmpty || phone.isNotEmpty) {
            result[contactId] = (name: name, phone: phone);
          }
        }
      });
    } catch (_) {}
    return result;
  }

  Future<Map<String, String>> _contactAvatarOverridesMap() async {
    final uid = userId;
    if (uid == null) {
      return const {};
    }
    final result = <String, String>{};
    try {
      final local = await LocalPreferences.loadContactAvatars(uid);
      result.addAll(local);
    } catch (_) {}
    try {
      final me = await _myProfile();
      final privacy =
          (me['privacy_settings'] as Map?)?.cast<String, dynamic>() ??
              const <String, dynamic>{};
      final avatars =
          (privacy['contact_avatars'] as Map?)?.cast<String, dynamic>() ??
              const <String, dynamic>{};
      avatars.forEach((contactId, raw) {
        if (raw is String) {
          result[contactId] = raw.trim();
        }
      });
    } catch (_) {}
    final cached = _contactAvatarOverridesCache[uid];
    if (cached != null) {
      result.addAll(cached);
    }
    return result;
  }

  static bool _isMissingDbObject(Object error) {
    if (error is! PostgrestException) {
      return false;
    }
    final msg = '${error.code ?? ''} ${error.message}'.toLowerCase();
    return error.code == 'PGRST202' ||
        error.code == 'PGRST205' ||
        error.code == '42883' ||
        error.code == '42P01' ||
        msg.contains('does not exist') ||
        msg.contains('could not find the function') ||
        msg.contains('could not find the table');
  }

  static String _phoneSuffix(String? raw) {
    if (raw == null || raw.isEmpty) {
      return '';
    }
    final digits = raw.replaceAll(RegExp(r'\D'), '');
    if (digits.isEmpty) {
      return '';
    }
    return digits.length > 9 ? digits.substring(digits.length - 9) : digits;
  }

  Future<Map<String, String>> _avatarsByPhoneMap(List<String> phones) async {
    final cleaned = phones
        .map((p) => p.trim())
        .where((p) => _phoneSuffix(p).isNotEmpty)
        .toSet()
        .toList();
    if (cleaned.isEmpty) {
      return const {};
    }
    final result = <String, String>{};
    try {
      final rows = await _client.rpc(
        'lookup_avatars_by_phone',
        params: {'p_phones': cleaned},
      ) as List;
      for (final dynamic r in rows) {
        final row = r as Map<String, dynamic>;
        final suffix = _phoneSuffix(row['phone'] as String?);
        final avatar = (row['avatar_url'] as String?)?.trim() ?? '';
        if (suffix.isNotEmpty && avatar.isNotEmpty) {
          result[suffix] = avatar;
        }
      }
      if (result.isNotEmpty) {
        return result;
      }
    } catch (_) {}

    // Fallback across profiles visible via RLS (conversation peers + self).
    try {
      final rows = await _client
          .from('profiles')
          .select('phone, avatar_url')
          .not('avatar_url', 'is', null) as List;
      for (final dynamic r in rows) {
        final row = r as Map<String, dynamic>;
        final suffix = _phoneSuffix(row['phone'] as String?);
        final avatar = (row['avatar_url'] as String?)?.trim() ?? '';
        if (suffix.isNotEmpty && avatar.isNotEmpty) {
          result[suffix] = avatar;
        }
      }
    } catch (_) {}
    return result;
  }

  Future<Map<String, String>> _chatLanguagesMap() async {
    final uid = userId;
    if (uid == null) {
      return const {};
    }
    final result = <String, String>{};
    try {
      final local = await LocalPreferences.loadChatLanguages(uid);
      local.forEach((k, v) {
        if (v.trim().isNotEmpty) {
          result[k] = v.trim();
        }
      });
    } catch (_) {}
    try {
      final me = await _myProfile();
      final privacy =
          (me['privacy_settings'] as Map?)?.cast<String, dynamic>() ??
              const <String, dynamic>{};
      final chatLangs =
          (privacy['chat_languages'] as Map?)?.cast<String, dynamic>() ??
              const <String, dynamic>{};
      chatLangs.forEach((k, v) {
        final val = (v as String?)?.trim() ?? '';
        if (val.isNotEmpty) {
          result[k] = val;
        }
      });
    } catch (_) {}
    try {
      final rows = await _client
          .from('conversation_members')
          .select('conversation_id, preferred_language')
          .eq('user_id', uid)
          .isFilter('left_at', null) as List;
      for (final dynamic r in rows) {
        final row = r as Map<String, dynamic>;
        final lang = (row['preferred_language'] as String?)?.trim() ?? '';
        if (lang.isNotEmpty) {
          result[row['conversation_id'] as String] = lang;
        }
      }
    } catch (_) {}
    return result;
  }

  Future<List<Chat>> listConversations() async {
    unawaited(ensureE2eePublicKey());
final initial = await Future.wait<dynamic>([
  _client.rpc('list_conversations'),
  _savedContactsMap(),
  _chatLanguagesMap(),
  _myProfile(),
  _contactAvatarOverridesMap(),
]);

final rows = initial[0] as List;

final overrides =
    initial[1] as Map<String, ({String name, String phone})>;

final chatLangs = initial[2] as Map<String, String>;

final me = initial[3] as Map<String, dynamic>;

final avatarOverrides = initial[4];
    final globalLang = (me['preferred_language'] as String?) ?? 'en';
    final style = (me['preferred_translation_style'] as String?) ?? 'natural';

    final mutedMap = <String, bool>{};
    if (userId != null) {
      try {
        final memberPrefs = await _client
            .from('conversation_members')
            .select('conversation_id, notification_preferences')
            .eq('user_id', userId!)
            .isFilter('left_at', null) as List;
        for (final dynamic r in memberPrefs) {
          final m = r as Map<String, dynamic>;
          final cid = m['conversation_id'] as String?;
          final np =
              (m['notification_preferences'] as Map?)?.cast<String, dynamic>();
          if (cid != null && np != null) {
            mutedMap[cid] = np['muted'] == true;
          }
        }
      } catch (_) {}
    }

    // Load peer phones + avatars directly from profiles (RLS allows shared conversations).
    final otherIds = <String>{
      for (final dynamic r in rows)
        if ((r as Map<String, dynamic>)['conversation_type'] == 'direct' &&
            r['other_user_id'] != null)
          r['other_user_id'] as String,
    };
    final peerProfiles = <String, ({String? phone, String? avatarUrl})>{};
    if (otherIds.isNotEmpty) {
      try {
        final profRows = await _client
            .from('profiles')
            .select('id, phone, avatar_url')
            .inFilter('id', otherIds.toList()) as List;
        for (final dynamic r in profRows) {
          final row = r as Map<String, dynamic>;
          peerProfiles[row['id'] as String] = (
            phone: row['phone'] as String?,
            avatarUrl: row['avatar_url'] as String?,
          );
        }
      } catch (_) {}
    }

    // Collect phones (profile phones + custom saved phones) to trace profile photos.
    final lookupPhones = <String>[];
    for (final id in otherIds) {
      final pp = peerProfiles[id];
      if (pp?.phone != null && pp!.phone!.trim().isNotEmpty) {
        lookupPhones.add(pp.phone!);
      }
      final ov = overrides[id];
      if (ov != null && ov.phone.trim().isNotEmpty) {
        lookupPhones.add(ov.phone);
      }
    }
    final avatarsByPhone = await _avatarsByPhoneMap(lookupPhones);

    final chats = <Chat>[];
    for (final dynamic r in rows) {
      final row = r as Map<String, dynamic>;
      final convId = row['id'] as String;
      final isGroup = row['conversation_type'] == 'group';
      final otherUserId = row['other_user_id'] as String?;
      final override =
          !isGroup && otherUserId != null ? overrides[otherUserId] : null;
      final peer = otherUserId != null ? peerProfiles[otherUserId] : null;

      final resolvedPhone = (override != null && override.phone.isNotEmpty)
          ? override.phone
          : peer?.phone;

      final deviceSavedName = !isGroup
          ? DeviceContactsService.instance.savedNameForPhone(resolvedPhone)
          : null;

      final serverName = (row['name'] as String?) ?? '';
      final resolvedName = (override != null && override.name.isNotEmpty)
          ? override.name
          : (deviceSavedName != null && deviceSavedName.isNotEmpty)
              ? deviceSavedName
              : serverName;

      String? resolvedAvatar;
      if (!isGroup &&
          otherUserId != null &&
          avatarOverrides.containsKey(otherUserId)) {
        final overridden = avatarOverrides[otherUserId]!.trim();
        resolvedAvatar = overridden.isEmpty ? null : overridden;
      } else {
        resolvedAvatar = (row['avatar_url'] as String?)?.trim();
        if ((resolvedAvatar == null || resolvedAvatar.isEmpty) && !isGroup) {
          resolvedAvatar = peer?.avatarUrl?.trim();
        }
        if ((resolvedAvatar == null || resolvedAvatar.isEmpty) && !isGroup) {
          final phoneSuffix = _phoneSuffix(resolvedPhone);
          if (phoneSuffix.isNotEmpty) {
            resolvedAvatar = avatarsByPhone[phoneSuffix];
          }
        }
        if (resolvedAvatar != null && resolvedAvatar.isEmpty) {
          resolvedAvatar = null;
        }
      }

      var lastMsg = row['last_message_text'] as String?;
      if (E2eeService.isEncrypted(lastMsg) && userId != null) {
        final decrypted = await E2eeService.instance.decryptEnvelope(
          userId: userId!,
          envelope: lastMsg!,
        );
        lastMsg = decrypted ?? '🔒 Encrypted message';
      }
      var lastMsgAt =
          DateTime.tryParse(row['last_message_at'] as String? ?? '');
      var lastSenderId = row['last_message_sender_id'] as String?;
      var lastSenderName =
          (row['last_message_sender_name'] as String?)?.trim();
      var lastAttMime =
          (row['last_message_attachment_mime'] as String?)?.trim().toLowerCase();
      var lastAttName = (row['last_message_attachment_name'] as String?)?.trim();
      final isMarkerPreview =
          lastMsg != null && lastMsg.startsWith(Message.phoneChangeMarkerPrefix);
      if (isMarkerPreview) {
        lastMsg = null;
        lastMsgAt = null;
        lastSenderId = null;
        lastSenderName = null;
        lastAttMime = null;
        lastAttName = null;
      }

      if (lastSenderName != null && lastSenderName.isEmpty) {
        lastSenderName = null;
      }
      if (lastSenderId != null) {
        if (lastSenderId == userId) {
          lastSenderName = 'You';
        } else {
          final senderOverride = overrides[lastSenderId];
          if (senderOverride != null && senderOverride.name.trim().isNotEmpty) {
            lastSenderName = senderOverride.name.trim();
          }
        }
      }

      // Track the actual latest non-deleted message and resolve its translation
      // and sender name (for groups + per-chat language overrides + attachments).
      final effectiveLang = chatLangs[convId] ?? globalLang;
      final needsLatestLookup = isMarkerPreview ||
          effectiveLang != globalLang ||
          (lastMsg == null || lastMsg.isEmpty) ||
          (isGroup && lastSenderName == null);
      if (needsLatestLookup) {
        try {
          final latestRows = await _client
              .from('messages')
              .select(
                'sender_id, original_text, created_at, deleted_at, revision, '
                'sender:profiles(display_name, phone), '
                'message_attachments(mime_type, file_name), '
                'message_translations(target_language, translation_style, message_revision, translated_text, translation_status)',
              )
              .eq('conversation_id', convId)
              .isFilter('deleted_at', null)
              .not(
                'original_text',
                'like',
                '${Message.phoneChangeMarkerPrefix}%',
              )
              .order('conversation_sequence', ascending: false)
              .limit(1) as List;
          if (latestRows.isNotEmpty) {
            final msgRow = latestRows.first as Map<String, dynamic>;
            final senderId = msgRow['sender_id'] as String?;
            final mine = senderId == userId;
            final original = (msgRow['original_text'] as String?) ?? '';
            final rev = (msgRow['revision'] as num?)?.toInt() ?? 1;
            lastMsgAt =
                DateTime.tryParse(msgRow['created_at'] as String? ?? '') ??
                    lastMsgAt;

            lastSenderId = senderId;
            if (mine) {
              lastSenderName = 'You';
            } else if (senderId != null) {
              final ov = overrides[senderId];
              final senderMap = msgRow['sender'] as Map?;
              final profName =
                  ((senderMap?['display_name'] as String?) ?? '').trim();
              final profPhone = ((senderMap?['phone'] as String?) ?? '').trim();
              final resolvedSender = (ov != null && ov.name.trim().isNotEmpty)
                  ? ov.name.trim()
                  : (profName.isNotEmpty ? profName : profPhone);
              lastSenderName =
                  resolvedSender.isNotEmpty ? resolvedSender : lastSenderName;
            }

            final attList = (msgRow['message_attachments'] as List?)
                    ?.cast<Map<String, dynamic>>() ??
                const [];
            if (attList.isNotEmpty) {
              final att = attList.first;
              lastAttMime = (att['mime_type'] as String?)?.trim().toLowerCase();
              lastAttName = (att['file_name'] as String?)?.trim();
            }

            if (mine) {
              lastMsg = original;
            } else {
              final trs = (msgRow['message_translations'] as List?)
                      ?.cast<Map<String, dynamic>>() ??
                  const [];
              String? translated;
              for (final t in trs) {
                if (t['target_language'] == effectiveLang &&
                    t['translation_style'] == style &&
                    (t['message_revision'] as num?)?.toInt() == rev &&
                    t['translation_status'] == 'completed') {
                  translated = t['translated_text'] as String?;
                }
              }
              lastMsg = (translated != null && translated.isNotEmpty)
                  ? translated
                  : original;
            }
          }
        } catch (_) {}
      }

      if (lastMsg != null && Message.parsePhoneChangeMarker(lastMsg) != null) {
        lastMsg = null;
        lastMsgAt = null;
        lastSenderName = null;
        lastAttMime = null;
        lastAttName = null;
      }

      var unread = (row['unread_count'] as num?)?.toInt() ?? 0;
      if (isMarkerPreview && unread > 0) {
        unread = (unread - 1).clamp(0, 1 << 20);
      }

      chats.add(
        Chat(
          id: convId,
          name: resolvedName,
          photoPath: resolvedAvatar,
          lastMessage: lastMsg,
          lastMessageAt: lastMsgAt,
          otherUserId: otherUserId,
          otherUserPhone: resolvedPhone,
          lastMessageSenderId: isGroup ? lastSenderId : null,
          lastMessageSenderName: isGroup ? lastSenderName : null,
          lastMessageAttachmentMimeType: lastAttMime,
          lastMessageAttachmentFileName: lastAttName,
          unreadCount: unread,
          isFavourite: row['is_favourite'] as bool? ?? false,
          isGroup: isGroup,
          isMuted: mutedMap[convId] ?? false,
        ),
      );
    }
    return chats;
  }

  /// Updates the signed-in member's mute state on `conversation_members`,
  /// preserving other fields (such as `pinned_message`) in `notification_preferences`.
  Future<void> setChatMuted(String conversationId, bool muted) async {
    final uid = userId;
    if (uid == null) {
      return;
    }
    final existingRow = await _client
        .from('conversation_members')
        .select('notification_preferences')
        .eq('conversation_id', conversationId)
        .eq('user_id', uid)
        .isFilter('left_at', null)
        .maybeSingle();
    final prefs = Map<String, dynamic>.from(
      (existingRow?['notification_preferences'] as Map?)
              ?.cast<String, dynamic>() ??
          const <String, dynamic>{},
    );
    prefs['muted'] = muted;
    await _client
        .from('conversation_members')
        .update({'notification_preferences': prefs})
        .eq('conversation_id', conversationId)
        .eq('user_id', uid)
        .isFilter('left_at', null);
  }

  /// Loads permanent pinned-message states from Supabase (`conversation_members`
  /// `notification_preferences.pinned_message`) across all members of each
  /// conversation so pinned messages survive logout/relogin and sync across
  /// devices and participants.
  Future<Map<String, ChatPinState>> fetchPinnedMessageStates({
    String? conversationId,
  }) async {
    final uid = userId;
    if (uid == null) {
      return const {};
    }
    var query = _client
        .from('conversation_members')
        .select('conversation_id, user_id, notification_preferences');
    if (conversationId != null && conversationId.isNotEmpty) {
      query = query.eq('conversation_id', conversationId);
    }
    final rows = await query as List;

    final byConv = <String, List<Map<String, dynamic>>>{};
    for (final dynamic r in rows) {
      final row = r as Map<String, dynamic>;
      final cid = row['conversation_id'] as String?;
      final np =
          (row['notification_preferences'] as Map?)?.cast<String, dynamic>();
      final pinRaw = (np?['pinned_message'] as Map?)?.cast<String, dynamic>();
      if (cid == null || pinRaw == null) {
        continue;
      }
      byConv.putIfAbsent(cid, () => <Map<String, dynamic>>[]).add({
        ...pinRaw,
        '_member_user_id': row['user_id'] as String?,
      });
    }

    final result = <String, ChatPinState>{};
    byConv.forEach((cid, entries) {
      String? activeMessageId;
      DateTime? activePinnedAt;
      String? activePinnedById;
      String? activePinnedByName;
      DateTime? latestUpdatedAt;

      final seenEvents = <String>{};
      final mergedEvents = <ChatPinEvent>[];

      for (final entry in entries) {
        final memberUserId = entry['_member_user_id'] as String?;
        final updatedAt = DateTime.tryParse(
          (entry['updated_at'] as String?) ??
              (entry['pinned_at'] as String?) ??
              '',
        )?.toUtc();
        final entryMsgId = (entry['active_message_id'] as String?)?.trim();
        final entryById =
            ((entry['pinned_by_id'] as String?) ?? memberUserId ?? '').trim();
        final entryByName = (entry['pinned_by_name'] as String?)?.trim();

        final isNewer = latestUpdatedAt == null ||
            (updatedAt != null && !updatedAt.isBefore(latestUpdatedAt));
        if (isNewer) {
          latestUpdatedAt = updatedAt ?? latestUpdatedAt;
          activeMessageId =
              (entryMsgId == null || entryMsgId.isEmpty) ? null : entryMsgId;
          activePinnedAt = activeMessageId == null ? null : updatedAt;
          activePinnedById = activeMessageId == null || entryById.isEmpty
              ? null
              : entryById;
          activePinnedByName =
              activeMessageId == null ||
                      entryByName == null ||
                      entryByName.isEmpty
                  ? null
                  : entryByName;
        }

        final rawEvents = (entry['events'] as List?) ?? const [];
        for (final rawEv in rawEvents) {
          if (rawEv is! Map) {
            continue;
          }
          final ev = rawEv.cast<String, dynamic>();
          final evMsgId = ((ev['message_id'] as String?) ?? '').trim();
          if (evMsgId.isEmpty) {
            continue;
          }
          final evAtRaw = (ev['pinned_at'] as String?) ?? '';
          final evAt = DateTime.tryParse(evAtRaw)?.toUtc();
          final evById =
              ((ev['pinned_by_id'] as String?) ?? memberUserId ?? '').trim();
          final evByName = (ev['pinned_by_name'] as String?)?.trim();
          final dedupeKey = '$evMsgId|${evAt?.toIso8601String() ?? ''}|$evById';
          if (seenEvents.add(dedupeKey)) {
            mergedEvents.add((
              messageId: evMsgId,
              pinnedAt: evAt,
              pinnedById: evById.isEmpty ? null : evById,
              pinnedByName:
                  (evByName == null || evByName.isEmpty) ? null : evByName,
            ));
          }
        }
      }

      mergedEvents.sort((a, b) {
        final ta = a.pinnedAt;
        final tb = b.pinnedAt;
        if (ta == null && tb == null) {
          return 0;
        }
        if (ta == null) {
          return -1;
        }
        if (tb == null) {
          return 1;
        }
        return ta.compareTo(tb);
      });

      if (activeMessageId != null || mergedEvents.isNotEmpty) {
        result[cid] = (
          activeMessageId: activeMessageId,
          activePinnedAt: activePinnedAt,
          activePinnedById: activePinnedById,
          activePinnedByName: activePinnedByName,
          events: mergedEvents,
        );
      }
    });

    return result;
  }

  /// Permanently stores a pin or unpin action in Supabase on the signed-in
  /// user's `conversation_members.notification_preferences` row.
  Future<void> savePinnedMessageState({
    required String conversationId,
    required String? messageId,
    DateTime? pinnedAt,
    String? pinnedByName,
  }) async {
    final uid = userId;
    if (uid == null) {
      return;
    }
    final existingRow = await _client
        .from('conversation_members')
        .select('notification_preferences')
        .eq('conversation_id', conversationId)
        .eq('user_id', uid)
        .isFilter('left_at', null)
        .maybeSingle();
    final prefs = Map<String, dynamic>.from(
      (existingRow?['notification_preferences'] as Map?)
              ?.cast<String, dynamic>() ??
          const <String, dynamic>{},
    );
    final prevPin = Map<String, dynamic>.from(
      (prefs['pinned_message'] as Map?)?.cast<String, dynamic>() ??
          const <String, dynamic>{},
    );
    final prevEvents = List<Map<String, dynamic>>.from(
      ((prevPin['events'] as List?) ?? const [])
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e.cast<String, dynamic>())),
    );

    final cleanId =
        (messageId == null || messageId.trim().isEmpty) ? null : messageId.trim();
    final cleanName = (pinnedByName ?? '').trim();
    final effectiveAt = (pinnedAt ?? DateTime.now().toUtc()).toUtc();

    if (cleanId != null) {
      prevEvents.add({
        'message_id': cleanId,
        'pinned_at': effectiveAt.toIso8601String(),
        'pinned_by_id': uid,
        if (cleanName.isNotEmpty) 'pinned_by_name': cleanName,
      });
      if (prevEvents.length > 50) {
        prevEvents.removeRange(0, prevEvents.length - 50);
      }
    }

    prefs['pinned_message'] = {
      'active_message_id': cleanId,
      'updated_at': effectiveAt.toIso8601String(),
      'pinned_by_id': uid,
      'pinned_by_name': cleanId == null || cleanName.isEmpty ? null : cleanName,
      'events': prevEvents,
    };

    await _client
        .from('conversation_members')
        .update({'notification_preferences': prefs})
        .eq('conversation_id', conversationId)
        .eq('user_id', uid)
        .isFilter('left_at', null);
  }

  /// Matches the caller's device phone book against registered L2L users via
  /// `match_contacts_by_phone`, and merges any explicitly saved `user_contacts`
  /// so ONLY known/saved contacts using Link2Lanka are returned.
  Future<List<Contact>> matchDeviceContacts(
    Map<String, String> phoneToSavedName,
  ) async {
    final overrides = await _savedContactsMap();
    final avatarOverrides = await _contactAvatarOverridesMap();
    final byId = <String, Contact>{};

    Contact buildContact(
      String id,
      String fallbackName,
      String? phone,
      String? rawAvatar,
    ) {
      final suffix = _phoneSuffix(phone);
      final deviceName = suffix.isNotEmpty ? (phoneToSavedName[suffix] ?? '') : '';
      final override = overrides[id];
      final resolvedName = (override != null && override.name.isNotEmpty)
          ? override.name
          : deviceName.isNotEmpty
              ? deviceName
              : fallbackName;
      String? avatar;
      if (avatarOverrides.containsKey(id)) {
        final overridden = avatarOverrides[id]!.trim();
        avatar = overridden.isEmpty ? null : overridden;
      } else {
        avatar = rawAvatar?.trim();
        if (avatar != null && avatar.isEmpty) {
          avatar = null;
        }
      }
      return Contact(id: id, name: resolvedName, photoPath: avatar);
    }

    if (phoneToSavedName.isNotEmpty) {
      final rows = await _client.rpc(
        'match_contacts_by_phone',
        params: {'p_phones': phoneToSavedName.keys.toList()},
      ) as List;
      for (final dynamic r in rows) {
        final row = r as Map<String, dynamic>;
        final id = row['id'] as String;
        byId[id] = buildContact(
          id,
          (row['display_name'] as String?) ?? '',
          row['phone'] as String?,
          row['avatar_url'] as String?,
        );
      }
    }

    try {
      final saved = await listSavedContacts(includeDemo: false);
      for (final c in saved) {
        byId.putIfAbsent(c.id, () => c);
      }
    } catch (_) {
      // Best-effort merge when user_contacts RPC is unavailable.
    }

    final matched = byId.values.toList()
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return matched;
  }

  /// Returns ONLY contacts saved by the current user (`user_contacts`), plus
  /// the designated Demo Contact on Web when [includeDemo] is true.
  Future<List<Contact>> listSavedContacts({bool includeDemo = false}) async {
    final rows = await _client.rpc(
      'list_saved_contacts',
      params: {'p_include_demo': includeDemo},
    ) as List;
    final overrides = await _savedContactsMap();
    final avatarOverrides = await _contactAvatarOverridesMap();
    final result = <Contact>[];
    for (final dynamic r in rows) {
      final row = r as Map<String, dynamic>;
      final id = row['id'] as String;
      final override = overrides[id];
      final serverName = (row['display_name'] as String?) ?? '';
      final name = (override != null && override.name.isNotEmpty)
          ? override.name
          : serverName;
      String? avatar;
      if (avatarOverrides.containsKey(id)) {
        final overridden = avatarOverrides[id]!.trim();
        avatar = overridden.isEmpty ? null : overridden;
      } else {
        avatar = (row['avatar_url'] as String?)?.trim();
        if (avatar != null && avatar.isEmpty) {
          avatar = null;
        }
      }
      result.add(Contact(id: id, name: name, photoPath: avatar));
    }
    return result;
  }

  /// Looks up a registered Link2Lanka user by exact phone number (never exposes
  /// a public directory), saves them in `user_contacts`, and returns the Contact.
  Future<Contact> addContactByPhone({
    required String name,
    required String phone,
  }) async {
    final uid = userId;
    if (uid == null) {
      throw Exception('Not signed in');
    }
    final cleanName = name.trim();
    final cleanPhone = phone.trim();
    final rows = await _client.rpc(
      'add_contact_by_phone',
      params: {
        'p_phone': cleanPhone,
        'p_custom_name': cleanName.isEmpty ? null : cleanName,
      },
    ) as List;
    if (rows.isEmpty) {
      throw Exception('user_not_found');
    }
    final row = rows.first as Map<String, dynamic>;
    final id = row['id'] as String;
    final resolvedName = (row['display_name'] as String?) ?? cleanName;
    final resolvedPhone = (row['phone'] as String?) ?? cleanPhone;
    final avatar = (row['avatar_url'] as String?)?.trim();
    await LocalPreferences.saveSavedContact(
      uid,
      contactUserId: id,
      name: resolvedName,
      phone: resolvedPhone,
    );
    return Contact(
      id: id,
      name: resolvedName,
      photoPath: (avatar != null && avatar.isNotEmpty) ? avatar : null,
    );
  }

  Future<List<Contact>> searchUsers([String query = '']) async {
    final rows = await _client
        .rpc('search_users', params: {'p_query': query, 'p_limit': 100}) as List;
    final overrides = await _savedContactsMap();
    final avatarOverrides = await _contactAvatarOverridesMap();
    final phones = <String>[
      for (final ov in overrides.values)
        if (ov.phone.trim().isNotEmpty) ov.phone.trim(),
    ];
    final avatarsByPhone = await _avatarsByPhoneMap(phones);
    return rows.map((dynamic r) {
      final row = r as Map<String, dynamic>;
      final id = row['id'] as String;
      final override = overrides[id];
      final name = (override != null && override.name.isNotEmpty)
          ? override.name
          : ((row['display_name'] as String?) ?? '');
      String? avatar;
      if (avatarOverrides.containsKey(id)) {
        final overridden = avatarOverrides[id]!.trim();
        avatar = overridden.isEmpty ? null : overridden;
      } else {
        avatar = (row['avatar_url'] as String?)?.trim();
        if ((avatar == null || avatar.isEmpty) &&
            override != null &&
            override.phone.isNotEmpty) {
          avatar = avatarsByPhone[_phoneSuffix(override.phone)];
        }
      }
      return Contact(
        id: id,
        name: name,
        photoPath: (avatar != null && avatar.isNotEmpty) ? avatar : null,
      );
    }).toList();
  }

  Future<String> createDirect(String otherUserId) async {
    final id = await _client
        .rpc('create_direct_conversation', params: {'p_other_user': otherUserId});
    return id as String;
  }

  Future<String> createGroup(String name, List<String> memberIds) async {
    final id = await _client.rpc('create_group',
        params: {'p_name': name, 'p_member_ids': memberIds});
    return id as String;
  }

  Future<ConversationDetails?> conversationDetails(String conversationId) async {
    final row = await _client
        .from('conversations')
        .select('id, conversation_type, name, description, avatar_url')
        .eq('id', conversationId)
        .maybeSingle();
    if (row == null) {
      return null;
    }
    return ConversationDetails(
      id: row['id'] as String,
      isGroup: row['conversation_type'] == 'group',
      name: (row['name'] as String?) ?? '',
      description: row['description'] as String?,
      avatarUrl: row['avatar_url'] as String?,
    );
  }

  Future<bool> isActiveMember(String conversationId) async {
    final uid = userId;
    if (uid == null) {
      return false;
    }
    final row = await _client
        .from('conversation_members')
        .select('id')
        .eq('conversation_id', conversationId)
        .eq('user_id', uid)
        .isFilter('left_at', null)
        .maybeSingle();
    return row != null;
  }

  Future<List<GroupMember>> groupMembers(String conversationId) async {
    final rows = await _client
        .from('conversation_members')
        .select(
          'user_id, role, profile:profiles(display_name, phone, avatar_url, preferred_language)',
        )
        .eq('conversation_id', conversationId)
        .isFilter('left_at', null);
    return (rows as List).map((dynamic r) {
      final row = r as Map<String, dynamic>;
      final profile = row['profile'] as Map?;
      return GroupMember(
        userId: row['user_id'] as String,
        name: (profile?['display_name'] as String?) ?? '',
        role: row['role'] as String,
        phone: profile?['phone'] as String?,
        avatarUrl: profile?['avatar_url'] as String?,
        preferredLanguage: profile?['preferred_language'] as String?,
      );
    }).toList();
  }

  Future<void> updateGroup({
    required String conversationId,
    required String name,
    String? description,
    String? avatarUrl,
  }) async {
    final safeAvatar = avatarUrl != null
        ? await _normalizeAvatarForStorage(avatarUrl)
        : null;
    await _client.rpc('update_group', params: {
      'p_conversation_id': conversationId,
      'p_name': name,
      if (description != null) 'p_description': description,
      if (avatarUrl != null) 'p_avatar_url': safeAvatar ?? '',
    });
  }

  Future<void> groupAdd(String conversationId, List<String> userIds) =>
      _client.rpc('group_add_members',
          params: {'p_conversation_id': conversationId, 'p_user_ids': userIds});

  Future<void> groupRemove(String conversationId, String userId) =>
      _client.rpc('group_remove_member',
          params: {'p_conversation_id': conversationId, 'p_user_id': userId});

  Future<void> groupSetRole(String conversationId, String userId, String role) =>
      _client.rpc('group_set_role', params: {
        'p_conversation_id': conversationId,
        'p_user_id': userId,
        'p_role': role,
      });

  Future<void> transferGroupOwnership(
    String conversationId,
    String newOwnerId,
  ) =>
      _client.rpc('transfer_group_ownership', params: {
        'p_conversation_id': conversationId,
        'p_new_owner_id': newOwnerId,
      });

  Future<void> clearConversationHistory(String conversationId) => _client.rpc(
        'clear_conversation_history',
        params: {'p_conversation_id': conversationId},
      );

  static String buildInviteUrl(String token, {Uri? baseUri}) {
    final encoded = Uri.encodeComponent(token.trim());
    final base = baseUri ?? Uri.base;
    if (base.scheme == 'http' || base.scheme == 'https') {
      return Uri(
        scheme: base.scheme,
        host: base.host,
        port: base.hasPort ? base.port : null,
        path: base.path.isEmpty ? '/' : base.path,
        fragment: '/join/$encoded',
      ).toString();
    }
    return 'https://link2lanka.app/#/join/$encoded';
  }

  static final _validInviteTokenPattern = RegExp(r'^[A-Za-z0-9_-]+$');
  static final _invitePathPattern =
      RegExp(r'(?:^|[#/])join/([^/?#\s]+)', caseSensitive: false);

  static String? extractInviteToken(String rawInput) {
    final trimmed = rawInput.trim();
    if (trimmed.isEmpty) {
      return null;
    }
    String candidate;
    final match = _invitePathPattern.firstMatch(trimmed);
    if (match != null) {
      final rawSegment = (match.group(1) ?? '').trim();
      if (rawSegment.isEmpty) {
        return null;
      }
      try {
        candidate = Uri.decodeComponent(rawSegment).trim();
      } catch (_) {
        return null;
      }
    } else {
      candidate = trimmed;
    }
    if (!_validInviteTokenPattern.hasMatch(candidate)) {
      return null;
    }
    return candidate;
  }

  Future<GroupInviteLink> getOrCreateGroupInvite(
    String conversationId, {
    bool reset = false,
  }) async {
    final raw = await _client.rpc(
      'get_or_create_group_invite',
      params: {
        'p_conversation_id': conversationId,
        'p_force_reset': reset,
      },
    );
    final first = raw is List ? (raw.isEmpty ? null : raw.first) : raw;
    if (first is! Map) {
      throw const FormatException('Invalid group invite response');
    }
    final row = first.cast<String, dynamic>();
    final token = row['token'];
    if (token is! String || token.trim().isEmpty) {
      throw const FormatException('Missing group invite token');
    }
    return GroupInviteLink(
      token: token,
      createdAt: row['created_at'] == null
          ? null
          : DateTime.tryParse(row['created_at'] as String),
      expiresAt: row['expires_at'] == null
          ? null
          : DateTime.tryParse(row['expires_at'] as String),
    );
  }

  Future<void> revokeGroupInvite(String conversationId) => _client.rpc(
        'revoke_group_invite',
        params: {'p_conversation_id': conversationId},
      );

  Future<GroupInvitePreview> getGroupInviteInfo(String token) async {
    final raw = await _client.rpc(
      'get_group_invite_info',
      params: {'p_token': token.trim()},
    );
    final first = raw is List ? (raw.isEmpty ? null : raw.first) : raw;
    if (first is! Map) {
      throw const FormatException('Invalid group invite preview response');
    }
    final row = first.cast<String, dynamic>();
    final conversationId = row['conversation_id'];
    if (conversationId is! String || conversationId.trim().isEmpty) {
      throw const FormatException('Missing group conversation id');
    }
    final rawPreviews = (row['member_previews'] as List?) ?? const [];
    final memberPreviews = rawPreviews
        .whereType<Map>()
        .map((m) => (
              userId: (m['user_id'] as String?) ?? '',
              name: (m['display_name'] as String?) ?? 'Member',
              avatarUrl: m['avatar_url'] as String?,
            ))
        .toList(growable: false);
    return GroupInvitePreview(
      conversationId: conversationId,
      name: (row['name'] as String?) ?? '',
      description: row['description'] as String?,
      avatarUrl: row['avatar_url'] as String?,
      memberCount: (row['member_count'] as num?)?.toInt() ?? 0,
      isMember: row['is_member'] as bool? ?? false,
      expiresAt: row['expires_at'] == null
          ? null
          : DateTime.tryParse(row['expires_at'] as String),
      memberPreviews: memberPreviews,
    );
  }

  Future<String> joinGroupByInvite(String token) async {
    final id = await _client.rpc(
      'join_group_by_invite',
      params: {'p_token': token.trim()},
    );
    if (id is! String || id.trim().isEmpty) {
      throw const FormatException('Invalid joined conversation id');
    }
    return id;
  }

  Future<void> setFavourite(String conversationId, bool value) => _client
      .from('conversation_members')
      .update({'is_favourite': value})
      .eq('conversation_id', conversationId)
      .eq('user_id', userId!)
      .isFilter('left_at', null);

  // --------------------------------------------------- direct contact info

  Future<DirectContactInfo?> fetchDirectContactInfo(
    String conversationId,
  ) async {
    final uid = userId;
    if (uid == null) {
      return null;
    }

    try {
      final rows = await _client.rpc(
        'get_direct_contact_info',
        params: {'p_conversation_id': conversationId},
      ) as List;
      if (rows.isNotEmpty) {
        final row = rows.first as Map<String, dynamic>;
        final contactId = row['user_id'] as String;
        final profileName = (row['display_name'] as String?) ?? '';
        final profilePhone = row['phone'] as String?;
        final customName = (row['custom_name'] as String?)?.trim();
        final customPhone = (row['custom_phone'] as String?)?.trim();
        final overrides = await _savedContactsMap();
        final avatarOverrides = await _contactAvatarOverridesMap();
        final localOverride = overrides[contactId];
        final resolvedCustomName = (customName != null && customName.isNotEmpty)
            ? customName
            : (localOverride != null && localOverride.name.isNotEmpty
                ? localOverride.name
                : null);
        final resolvedCustomPhone =
            (customPhone != null && customPhone.isNotEmpty)
                ? customPhone
                : (localOverride != null && localOverride.phone.isNotEmpty
                    ? localOverride.phone
                    : null);
        final resolvedAvatar = avatarOverrides.containsKey(contactId)
            ? (avatarOverrides[contactId]!.isEmpty
                ? null
                : avatarOverrides[contactId])
            : row['avatar_url'] as String?;
        return DirectContactInfo(
          conversationId: conversationId,
          userId: contactId,
          name: resolvedCustomName ?? profileName,
          profileName: profileName,
          phone: resolvedCustomPhone ?? profilePhone,
          profilePhone: profilePhone,
          avatarUrl: resolvedAvatar,
          preferredLanguage: row['preferred_language'] as String?,
          customName: resolvedCustomName,
          customPhone: resolvedCustomPhone,
          blockedByMe: row['blocked_by_me'] as bool? ?? false,
          blockedByOther: row['blocked_by_other'] as bool? ?? false,
        );
      }
    } catch (error) {
      if (!_isMissingDbObject(error)) {
        rethrow;
      }
    }

    // Fallback when migration RPC is not yet deployed on the remote DB.
    final memberRows = await _client
        .from('conversation_members')
        .select(
          'user_id, profile:profiles(display_name, phone, avatar_url, preferred_language, privacy_settings)',
        )
        .eq('conversation_id', conversationId)
        .neq('user_id', uid)
        .limit(1) as List;

    if (memberRows.isEmpty) {
      return null;
    }

    final row = memberRows.first as Map<String, dynamic>;
    final contactId = row['user_id'] as String;
    final profile = (row['profile'] as Map?)?.cast<String, dynamic>() ??
        const <String, dynamic>{};
    final profileName = (profile['display_name'] as String?) ?? '';
    final profilePhone = profile['phone'] as String?;
    final overrides = await _savedContactsMap();
    final avatarOverrides = await _contactAvatarOverridesMap();
    final override = overrides[contactId];
    final customName =
        override != null && override.name.isNotEmpty ? override.name : null;
    final customPhone =
        override != null && override.phone.isNotEmpty ? override.phone : null;
    final resolvedAvatar = avatarOverrides.containsKey(contactId)
        ? (avatarOverrides[contactId]!.isEmpty
            ? null
            : avatarOverrides[contactId])
        : profile['avatar_url'] as String?;

    final myProfile = await _myProfile(refresh: true);
    final myBlocked = _blockedIdsFromPrivacy(myProfile['privacy_settings']);
    final localBlocked = await LocalPreferences.loadBlockedUsers(uid);
    final peerBlocked = _blockedIdsFromPrivacy(profile['privacy_settings']);

    var blockedByMe = myBlocked.contains(contactId) || localBlocked.contains(contactId);
    var blockedByOther = peerBlocked.contains(uid);

    // Also inspect blocked_users table directly if it exists.
    try {
      final blocks = await _client
          .from('blocked_users')
          .select('blocker_id, blocked_id')
          .or('and(blocker_id.eq.$uid,blocked_id.eq.$contactId),and(blocker_id.eq.$contactId,blocked_id.eq.$uid)') as List;
      for (final dynamic b in blocks) {
        final bm = b as Map<String, dynamic>;
        if (bm['blocker_id'] == uid && bm['blocked_id'] == contactId) {
          blockedByMe = true;
        } else if (bm['blocker_id'] == contactId && bm['blocked_id'] == uid) {
          blockedByOther = true;
        }
      }
    } catch (_) {}

    return DirectContactInfo(
      conversationId: conversationId,
      userId: contactId,
      name: customName ?? profileName,
      profileName: profileName,
      phone: customPhone ?? profilePhone,
      profilePhone: profilePhone,
      avatarUrl: resolvedAvatar,
      preferredLanguage: profile['preferred_language'] as String?,
      customName: customName,
      customPhone: customPhone,
      blockedByMe: blockedByMe,
      blockedByOther: blockedByOther,
    );
  }

  static Set<String> _blockedIdsFromPrivacy(dynamic rawPrivacy) {
    final privacy = (rawPrivacy as Map?)?.cast<String, dynamic>() ??
        const <String, dynamic>{};
    final list = privacy['blocked_users'];
    if (list is List) {
      return list.whereType<String>().toSet();
    }
    return const {};
  }

  Future<DirectBlockStatus> getDirectBlockStatus(String conversationId) async {
    final uid = userId;
    if (uid == null) {
      return const DirectBlockStatus();
    }
    final conv = await conversationDetails(conversationId);
    if (conv == null || conv.isGroup) {
      return const DirectBlockStatus();
    }
    final info = await fetchDirectContactInfo(conversationId);
    if (info == null) {
      return const DirectBlockStatus();
    }
    return DirectBlockStatus(
      otherUserId: info.userId,
      blockedByMe: info.blockedByMe,
      blockedByOther: info.blockedByOther,
    );
  }

  /// Returns any locally/server saved contact override `(name, phone)` for [contactUserId].
  Future<({String name, String phone})?> getSavedContactOverride(
    String contactUserId,
  ) async {
    final map = await _savedContactsMap();
    return map[contactUserId];
  }

  Future<void> saveContactOverride({
    required String contactUserId,
    required String name,
    required String phone,
  }) async {
    final uid = userId;
    if (uid == null) {
      throw Exception('Not signed in');
    }
    final cleanName = name.trim();
    final cleanPhone = phone.trim();
    if (cleanName.isEmpty) {
      throw Exception('Contact name cannot be empty');
    }

    await LocalPreferences.saveSavedContact(
      uid,
      contactUserId: contactUserId,
      name: cleanName,
      phone: cleanPhone,
    );

    var savedToTable = false;
    try {
      await _client.rpc('upsert_user_contact', params: {
        'p_contact_user_id': contactUserId,
        'p_custom_name': cleanName,
        'p_custom_phone': cleanPhone.isEmpty ? null : cleanPhone,
      });
      savedToTable = true;
    } catch (error) {
      if (!_isMissingDbObject(error)) {
        rethrow;
      }
    }

    if (!savedToTable) {
      final row = await _myProfile(refresh: true);
      final privacy =
          Map<String, dynamic>.from(
            (row['privacy_settings'] as Map?)?.cast<String, dynamic>() ??
                const <String, dynamic>{},
          );
      final saved = Map<String, dynamic>.from(
        (privacy['saved_contacts'] as Map?)?.cast<String, dynamic>() ??
            const <String, dynamic>{},
      );
      saved[contactUserId] = {
        'name': cleanName,
        'phone': cleanPhone,
      };
      privacy['saved_contacts'] = saved;
      await _client
          .from('profiles')
          .update({'privacy_settings': privacy}).eq('id', uid);
      _myProfileRow = null;
    }
  }

  /// Saves a per-user contact avatar override (or empty string when deleted)
  /// both locally and in the current user's `profiles.privacy_settings`.
  Future<void> saveContactAvatarOverride({
    required String contactUserId,
    required String? avatarUrl,
  }) async {
    final uid = userId;
    if (uid == null) {
      throw Exception('Not signed in');
    }
    final cleanAvatar = (avatarUrl ?? '').trim();
    (_contactAvatarOverridesCache[uid] ??= <String, String>{})[contactUserId] =
        cleanAvatar;

    await LocalPreferences.saveContactAvatar(
      uid,
      contactUserId: contactUserId,
      avatarUrl: cleanAvatar,
    );

    final row = await _myProfile(refresh: true);
    final privacy = Map<String, dynamic>.from(
      (row['privacy_settings'] as Map?)?.cast<String, dynamic>() ??
          const <String, dynamic>{},
    );
    final avatars = Map<String, dynamic>.from(
      (privacy['contact_avatars'] as Map?)?.cast<String, dynamic>() ??
          const <String, dynamic>{},
    );
    avatars[contactUserId] = cleanAvatar;
    privacy['contact_avatars'] = avatars;
    await _client
        .from('profiles')
        .update({'privacy_settings': privacy}).eq('id', uid);
    _myProfileRow = null;
  }

  Future<void> blockUser(String targetUserId) async {
    final uid = userId;
    if (uid == null) {
      throw Exception('Not signed in');
    }

    final local = await LocalPreferences.loadBlockedUsers(uid);
    local.add(targetUserId);
    await LocalPreferences.saveBlockedUsers(uid, local);

    var persistedInTable = false;
    try {
      await _client.rpc(
        'block_user',
        params: {'p_target_user_id': targetUserId},
      );
      persistedInTable = true;
    } catch (error) {
      if (!_isMissingDbObject(error)) {
        rethrow;
      }
    }

    if (!persistedInTable) {
      final row = await _myProfile(refresh: true);
      final privacy = Map<String, dynamic>.from(
        (row['privacy_settings'] as Map?)?.cast<String, dynamic>() ??
            const <String, dynamic>{},
      );
      final blocked = _blockedIdsFromPrivacy(privacy).toSet()..add(targetUserId);
      privacy['blocked_users'] = blocked.toList();
      await _client
          .from('profiles')
          .update({'privacy_settings': privacy}).eq('id', uid);
      _myProfileRow = null;
    }
  }

  Future<void> unblockUser(String targetUserId) async {
    final uid = userId;
    if (uid == null) {
      throw Exception('Not signed in');
    }

    final local = await LocalPreferences.loadBlockedUsers(uid);
    local.remove(targetUserId);
    await LocalPreferences.saveBlockedUsers(uid, local);

    var persistedInTable = false;
    try {
      await _client.rpc(
        'unblock_user',
        params: {'p_target_user_id': targetUserId},
      );
      persistedInTable = true;
    } catch (error) {
      if (!_isMissingDbObject(error)) {
        rethrow;
      }
    }

    if (!persistedInTable) {
      final row = await _myProfile(refresh: true);
      final privacy = Map<String, dynamic>.from(
        (row['privacy_settings'] as Map?)?.cast<String, dynamic>() ??
            const <String, dynamic>{},
      );
      final blocked = _blockedIdsFromPrivacy(privacy).toSet()
        ..remove(targetUserId);
      privacy['blocked_users'] = blocked.toList();
      await _client
          .from('profiles')
          .update({'privacy_settings': privacy}).eq('id', uid);
      _myProfileRow = null;
    }
  }

  Future<List<CommonGroup>> groupsInCommon(String otherUserId) async {
    final uid = userId;
    if (uid == null) {
      return const [];
    }
    try {
      final rows = await _client.rpc(
        'groups_in_common',
        params: {'p_other_user_id': otherUserId},
      ) as List;
      return rows.map((dynamic r) {
        final row = r as Map<String, dynamic>;
        return CommonGroup(
          id: row['id'] as String,
          name: (row['name'] as String?) ?? '',
          avatarUrl: row['avatar_url'] as String?,
          memberCount: (row['member_count'] as num?)?.toInt() ?? 0,
          memberNames: row['member_names'] as String?,
        );
      }).toList();
    } catch (error) {
      if (!_isMissingDbObject(error)) {
        rethrow;
      }
    }

    // Fallback using existing conversation_members RLS.
    final myMemberships = await _client
        .from('conversation_members')
        .select('conversation_id, conversation:conversations(id, conversation_type, name, avatar_url)')
        .eq('user_id', uid)
        .isFilter('left_at', null) as List;

    final myGroupConvs = <String, Map<String, dynamic>>{};
    for (final dynamic r in myMemberships) {
      final row = r as Map<String, dynamic>;
      final conv = (row['conversation'] as Map?)?.cast<String, dynamic>();
      if (conv != null && conv['conversation_type'] == 'group') {
        myGroupConvs[conv['id'] as String] = conv;
      }
    }
    if (myGroupConvs.isEmpty) {
      return const [];
    }

    final sharedMembers = await _client
        .from('conversation_members')
        .select('conversation_id, user_id, profile:profiles(display_name)')
        .inFilter('conversation_id', myGroupConvs.keys.toList())
        .isFilter('left_at', null) as List;

    final membersByConv = <String, List<({String userId, String name})>>{};
    for (final dynamic r in sharedMembers) {
      final row = r as Map<String, dynamic>;
      final cid = row['conversation_id'] as String;
      final mUid = row['user_id'] as String;
      final mName =
          ((row['profile'] as Map?)?['display_name'] as String?) ?? '';
      membersByConv.putIfAbsent(cid, () => []).add((userId: mUid, name: mName));
    }

    final groups = <CommonGroup>[];
    myGroupConvs.forEach((cid, conv) {
      final members = membersByConv[cid] ?? const [];
      if (members.any((m) => m.userId == otherUserId)) {
        final otherNames = members
            .where((m) => m.userId != uid && m.name.trim().isNotEmpty)
            .map((m) => m.name.trim())
            .toList()
          ..sort();
        groups.add(
          CommonGroup(
            id: cid,
            name: (conv['name'] as String?) ?? '',
            avatarUrl: conv['avatar_url'] as String?,
            memberCount: members.length,
            memberNames: otherNames.isEmpty ? null : otherNames.join(', '),
          ),
        );
      }
    });
    return groups;
  }

  // ------------------------------------------------ per-chat translation language

  Future<String?> getConversationLanguage(String conversationId) async {
    final uid = userId;
    if (uid == null) {
      return null;
    }

    try {
      final row = await _client
          .from('conversation_members')
          .select('preferred_language')
          .eq('conversation_id', conversationId)
          .eq('user_id', uid)
          .isFilter('left_at', null)
          .maybeSingle();
      final dbLang = (row?['preferred_language'] as String?)?.trim();
      if (dbLang != null && dbLang.isNotEmpty) {
        return dbLang;
      }
    } catch (_) {
      // Column may not exist yet on remote DB; check privacy_settings & local prefs.
    }

    try {
      final me = await _myProfile();
      final privacy =
          (me['privacy_settings'] as Map?)?.cast<String, dynamic>() ??
              const <String, dynamic>{};
      final chatLangs =
          (privacy['chat_languages'] as Map?)?.cast<String, dynamic>() ??
              const <String, dynamic>{};
      final raw = (chatLangs[conversationId] as String?)?.trim();
      if (raw != null && raw.isNotEmpty) {
        return raw;
      }
    } catch (_) {}

    try {
      final local = await LocalPreferences.loadChatLanguages(uid);
      final raw = local[conversationId]?.trim();
      if (raw != null && raw.isNotEmpty) {
        return raw;
      }
    } catch (_) {}

    return null;
  }

  Future<void> setConversationLanguage(
    String conversationId,
    String? languageCode,
  ) async {
    final uid = userId;
    if (uid == null) {
      throw Exception('Not signed in');
    }
    final clean = (languageCode ?? '').trim();
    final effective = clean.isEmpty ? null : clean;

    await LocalPreferences.saveChatLanguage(uid, conversationId, effective);

    var savedToColumn = false;
    try {
      await _client.rpc('set_conversation_language', params: {
        'p_conversation_id': conversationId,
        'p_language': effective,
      });
      savedToColumn = true;
    } catch (error) {
      if (!_isMissingDbObject(error)) {
        rethrow;
      }
    }

    if (!savedToColumn) {
      final row = await _myProfile(refresh: true);
      final privacy = Map<String, dynamic>.from(
        (row['privacy_settings'] as Map?)?.cast<String, dynamic>() ??
            const <String, dynamic>{},
      );
      final chatLangs = Map<String, dynamic>.from(
        (privacy['chat_languages'] as Map?)?.cast<String, dynamic>() ??
            const <String, dynamic>{},
      );
      if (effective == null) {
        chatLangs.remove(conversationId);
      } else {
        chatLangs[conversationId] = effective;
      }
      privacy['chat_languages'] = chatLangs;
      await _client
          .from('profiles')
          .update({'privacy_settings': privacy}).eq('id', uid);
      _myProfileRow = null;
    }
  }

  // -------------------------------------------------------------- messages

  static const pageSize = 40;

  static int compareTimelineItems(Message a, Message b) {
    final seqCmp = a.sequence.compareTo(b.sequence);
    if (seqCmp != 0) {
      return seqCmp;
    }
    if (a.isSystemEvent != b.isSystemEvent) {
      return a.isSystemEvent ? 1 : -1;
    }
    final timeA = a.createdAt;
    final timeB = b.createdAt;
    if (timeA != null && timeB != null) {
      final timeCmp = timeA.compareTo(timeB);
      if (timeCmp != 0) {
        return timeCmp;
      }
    }
    return a.id.compareTo(b.id);
  }

  Future<List<Message>> fetchGroupEvents(
    String conversationId, {
    int? minSequence,
    int? beforeSequence,
    int limit = pageSize,
  }) async {
    try {
      var query = _client.from('group_events').select(
            'id, event_type, actor_id, target_user_id, conversation_sequence, '
            'metadata, created_at, '
            'actor:profiles!group_events_actor_id_fkey(display_name), '
            'target:profiles!group_events_target_user_id_fkey(display_name)',
          ).eq('conversation_id', conversationId);
      if (minSequence != null) {
        query = query.gte('conversation_sequence', minSequence);
      }
      if (beforeSequence != null) {
        query = query.lt('conversation_sequence', beforeSequence);
      }
      final rows = await query
          .order('conversation_sequence', ascending: false)
          .order('created_at', ascending: false)
          .limit(limit) as List;

      return rows
          .where((dynamic r) {
            final row = r as Map<String, dynamic>;
            return !(row['event_type'] == 'phone_number_changed' &&
                row['actor_id'] == userId);
          })
          .map((dynamic r) {
        final row = r as Map<String, dynamic>;
        final rawMeta = row['metadata'];
        final metadata = rawMeta is Map
            ? rawMeta.cast<String, dynamic>()
            : const <String, dynamic>{};
        final actorMap = row['actor'] as Map?;
        final targetMap = row['target'] as Map?;
        final msg = Message(
          id: row['id'] as String,
          text: '',
          isOutgoing: false,
          type: MessageType.system,
          sequence: (row['conversation_sequence'] as num?)?.toInt() ?? 0,
          createdAt: DateTime.tryParse(row['created_at'] as String? ?? ''),
          eventType: row['event_type'] as String?,
          eventActorId: row['actor_id'] as String?,
          eventActorName: actorMap?['display_name'] as String?,
          eventTargetUserId: row['target_user_id'] as String?,
          eventTargetName: targetMap?['display_name'] as String?,
          eventMetadata: metadata,
        );
        return Message(
          id: msg.id,
          text: msg.formatSystemEvent(currentUserId: userId),
          isOutgoing: false,
          type: MessageType.system,
          sequence: msg.sequence,
          createdAt: msg.createdAt,
          eventType: msg.eventType,
          eventActorId: msg.eventActorId,
          eventActorName: msg.eventActorName,
          eventTargetUserId: msg.eventTargetUserId,
          eventTargetName: msg.eventTargetName,
          eventMetadata: msg.eventMetadata,
        );
      }).toList();
    } on PostgrestException catch (error) {
      final text = '${error.code ?? ''} ${error.message}'.toLowerCase();
      if (error.code == 'PGRST205' ||
          error.code == '42P01' ||
          text.contains('group_events')) {
        return const [];
      }
      rethrow;
    }
  }

  /// Loads one page of messages (newest first by sequence), mapped for the
  /// signed-in reader: translation in their language/style, original kept.
  Future<List<Message>> fetchMessages(
    String conversationId, {
    int? beforeSequence,
    int limit = pageSize,
  }) async {
    var query = _client.from('messages').select(
          'id, sender_id, original_text, detected_language, conversation_sequence, '
          'created_at, deleted_at, reply_to_message_id, revision, client_message_id, '
          'sender:profiles(display_name, phone, avatar_url), '
          'message_translations(id, message_revision, target_language, translation_style, '
          'translated_text, translation_status, ambiguity_detected), '
          'message_attachments(id, storage_path, file_name, mime_type, file_size), '
          'message_receipts(user_id, delivered_at, read_at)',
        ).eq('conversation_id', conversationId);
    if (beforeSequence != null) {
      query = query.lt('conversation_sequence', beforeSequence);
    }

    final initial = await Future.wait<dynamic>([
      _myProfile(),
      getConversationLanguage(conversationId),
      query.order('conversation_sequence', ascending: false).limit(limit),
    ]);
    final me = initial[0] as Map<String, dynamic>;
    final chatOverrideLang = initial[1] as String?;
    final rows = initial[2] as List;
    final lang = chatOverrideLang ?? (me['preferred_language'] as String);
    final style = me['preferred_translation_style'] as String;

    // Resolve reply previews and attachment signed URLs in parallel.
    final byId = <String, Map<String, dynamic>>{
      for (final r in rows) (r as Map<String, dynamic>)['id'] as String: r,
    };
    final missing = <String>{
      for (final r in rows)
        if (r['reply_to_message_id'] != null &&
            !byId.containsKey(r['reply_to_message_id']))
          r['reply_to_message_id'] as String,
    };
    final attachmentPaths = <String>{};
    for (final dynamic r in rows) {
      final row = r as Map<String, dynamic>;
      if (row['deleted_at'] != null) continue;
      final attachments = (row['message_attachments'] as List?)
              ?.cast<Map<String, dynamic>>() ??
          const [];
      if (attachments.isNotEmpty) {
        final path = (attachments.first['storage_path'] as String?)?.trim();
        if (path != null && path.isNotEmpty) {
          attachmentPaths.add(path);
        }
      }
    }

    final hasFullMessagePage = rows.length >= limit;
    final minSeq = hasFullMessagePage && rows.isNotEmpty
        ? ((rows.last as Map<String, dynamic>)['conversation_sequence'] as num)
            .toInt()
        : null;

    final secondary = await Future.wait<dynamic>([
      if (missing.isNotEmpty)
        _client
            .from('messages')
            .select(
              'id, sender_id, original_text, revision, '
              'sender:profiles(display_name, phone), '
              'message_translations(target_language, translation_style, '
              'translation_status, translated_text, message_revision)',
            )
            .inFilter('id', missing.toList())
      else
        Future<List<dynamic>>.value(const []),
      if (attachmentPaths.isNotEmpty)
        Future.wait(
          attachmentPaths.map((p) async => MapEntry(p, await _resolveAttachmentUrl(p))),
        )
      else
        Future<List<MapEntry<String, String?>>>.value(const []),
      fetchGroupEvents(
        conversationId,
        minSequence: minSeq,
        beforeSequence: beforeSequence,
        limit: limit,
      ),
    ]);

    final extra = secondary[0] as List;
    for (final r in extra) {
      byId[(r as Map<String, dynamic>)['id'] as String] = r;
    }
    final resolvedUrls = <String, String?>{
      for (final entry in (secondary[1] as List<MapEntry<String, String?>>))
        entry.key: entry.value,
    };
    final events = secondary[2] as List<Message>;

    // Pre-decrypt and pre-translate any E2EE rows in parallel so chats with
    // multiple encrypted messages load in a single round-trip instead of N.
    final e2eeResolved = <String, ({
      String original,
      bool decrypted,
      ({String text, String lang, bool ambiguous})? translation,
    })>{};
    final e2eeFutures = <Future<void>>[];
    for (final dynamic r in rows) {
      final row = r as Map<String, dynamic>;
      final deleted = row['deleted_at'] != null;
      final rawOriginal = row['original_text'] as String;
      if (deleted || !E2eeService.isEncrypted(rawOriginal)) continue;
      final rowId = row['id'] as String;
      final mine = row['sender_id'] == userId;
      e2eeFutures.add(() async {
        final dec = userId == null
            ? null
            : await E2eeService.instance.decryptEnvelope(
                userId: userId!,
                envelope: rawOriginal,
              );
        if (dec == null) {
          e2eeResolved[rowId] = (
            original: '🔒 Encrypted message',
            decrypted: false,
            translation: null,
          );
          return;
        }
        ({String text, String lang, bool ambiguous})? eph;
        if (!mine) {
          eph = await _translateEphemeral(
            messageId: rowId,
            plaintext: dec,
            targetLanguage: lang,
            translationStyle: style,
          );
        }
        e2eeResolved[rowId] = (
          original: dec,
          decrypted: true,
          translation: eph,
        );
      }());
    }
    if (e2eeFutures.isNotEmpty) {
      await Future.wait(e2eeFutures);
    }

    final result = <Message>[];
    for (final dynamic r in rows) {
      final row = r as Map<String, dynamic>;
      final mine = row['sender_id'] == userId;
      final deleted = row['deleted_at'] != null;
      final rawOriginal = row['original_text'] as String;
      final rowId = row['id'] as String;
      final e2eeData = e2eeResolved[rowId];
      final isE2ee = e2eeData != null;
      final original = isE2ee ? e2eeData.original : rawOriginal;
      final e2eeDecrypted = isE2ee && e2eeData.decrypted;
      final e2eeFailedDecrypt = isE2ee && !e2eeData.decrypted;
      final revision = row['revision'] as int;
      final translations =
          (row['message_translations'] as List?)?.cast<Map<String, dynamic>>() ??
              const [];
      Map<String, dynamic>? tr;
      for (final t in translations) {
        if (t['target_language'] == lang &&
            t['translation_style'] == style &&
            t['message_revision'] == revision) {
          tr = t;
        }
      }
      var status = tr?['translation_status'] as String?;
      var translated = tr?['translated_text'] as String?;
      var completed = status == 'completed' && (translated?.isNotEmpty ?? false);
      var detectedLang = row['detected_language'] as String?;
      var ambiguityDetected = tr?['ambiguity_detected'] == true;

      if (isE2ee && e2eeDecrypted && !mine) {
        final eph = e2eeData.translation;
        if (eph != null) {
          translated = eph.text;
          completed = true;
          status = 'completed';
          if (eph.lang.isNotEmpty) detectedLang = eph.lang;
          ambiguityDetected = eph.ambiguous;
        } else {
          completed = true;
          translated = original;
          status = 'completed';
        }
      } else if (isE2ee && e2eeFailedDecrypt) {
        completed = true;
        translated = original;
        status = 'completed';
      }
      final replyId = row['reply_to_message_id'] as String?;
      final replyRow = replyId == null ? null : byId[replyId];
      String? replyPreview;
      String? replyToSenderName;
      if (replyRow != null) {
        final replyMine = replyRow['sender_id'] == userId;
        final replySenderMap = replyRow['sender'] as Map?;
        final rawSenderName =
            ((replySenderMap?['display_name'] as String?) ?? '').trim();
        final rawSenderPhone =
            ((replySenderMap?['phone'] as String?) ?? '').trim();
        replyToSenderName = replyMine
            ? 'You'
            : (rawSenderName.isNotEmpty
                ? rawSenderName
                : (rawSenderPhone.isNotEmpty ? rawSenderPhone : null));

        final replyOrig = (replyRow['original_text'] as String?) ?? '';
        final replyRev = (replyRow['revision'] as int?) ?? 1;
        final replyTranslations = (replyRow['message_translations'] as List?)
                ?.cast<Map<String, dynamic>>() ??
            const [];
        String? replyTranslated;
        if (!replyMine) {
          for (final t in replyTranslations) {
            if (t['target_language'] == lang &&
                t['translation_style'] == style &&
                t['message_revision'] == replyRev &&
                t['translation_status'] == 'completed') {
              final cand = t['translated_text'] as String?;
              if (cand != null && cand.isNotEmpty) {
                replyTranslated = cand;
              }
            }
          }
        }
        replyPreview = replyTranslated ?? replyOrig;
      }


      String? attId;
      String? attUrl;
      String? attMime;
      String? attName;

      final attachments = (row['message_attachments'] as List?)
              ?.cast<Map<String, dynamic>>() ??
          const [];

      if (attachments.isNotEmpty && !deleted) {
        final att = attachments.first;
        attId = att['id'] as String?;
        attMime = (att['mime_type'] as String?)?.toLowerCase();
        attName = att['file_name'] as String?;
        final path = (att['storage_path'] as String?)?.trim();

        if (path != null && path.isNotEmpty) {
          attUrl = resolvedUrls[path];
        }
      }

      final rawReceipts =
          (row['message_receipts'] as List?)?.cast<Map<String, dynamic>>() ??
              const [];

      final targetReceipts = mine
          ? rawReceipts.where((r) => r['user_id'] != userId).toList()
          : rawReceipts.where((r) => r['user_id'] == userId).toList();

      final effectiveReceipts =
          targetReceipts.isNotEmpty ? targetReceipts : rawReceipts;

      final readAt = _extractReceiptTime(effectiveReceipts, 'read_at');
      final deliveredAt =
          _extractReceiptTime(effectiveReceipts, 'delivered_at') ?? readAt;

      final phoneMarker =
          deleted ? null : Message.parsePhoneChangeMarker(original);
      if (phoneMarker != null) {
        final actorId = phoneMarker.actorId.isNotEmpty
            ? phoneMarker.actorId
            : (row['sender_id'] as String?);
        // Never show a user's own phone-change notice back to themselves.
        if (actorId != null && actorId == userId) {
          continue;
        }
        final senderName = (row['sender'] as Map?)?['display_name'] as String?;
        final sysMsg = Message(
          id: row['id'] as String,
          text: '',
          isOutgoing: false,
          type: MessageType.system,
          sequence: (row['conversation_sequence'] as num).toInt(),
          createdAt: DateTime.tryParse(row['created_at'] as String? ?? ''),
          eventType: 'phone_number_changed',
          eventActorId: actorId,
          eventActorName: senderName ?? phoneMarker.actorName,
          eventTargetUserId: actorId,
          eventTargetName: senderName ?? phoneMarker.actorName,
          eventMetadata: {
            'old_phone': phoneMarker.oldPhone,
            'new_phone': phoneMarker.newPhone,
            'actor_name': phoneMarker.actorName,
          },
        );
        result.add(
          Message(
            id: sysMsg.id,
            text: sysMsg.formatSystemEvent(currentUserId: userId),
            isOutgoing: false,
            type: MessageType.system,
            sequence: sysMsg.sequence,
            createdAt: sysMsg.createdAt,
            eventType: sysMsg.eventType,
            eventActorId: sysMsg.eventActorId,
            eventActorName: sysMsg.eventActorName,
            eventTargetUserId: sysMsg.eventTargetUserId,
            eventTargetName: sysMsg.eventTargetName,
            eventMetadata: sysMsg.eventMetadata,
          ),
        );
        continue;
      }

      result.add(
        Message(
          id: row['id'] as String,
          text: deleted
              ? ''
              : mine
                  ? original
                  : (completed ? translated! : original),
          isOutgoing: mine,
          originalText: original,
          sourceLanguage: AppLanguages.byCode(
                    detectedLang,
                  )?.name ??
              detectedLang ??
              '',
          senderId: row['sender_id'] as String?,
          senderName: (row['sender'] as Map?)?['display_name'] as String?,
          senderPhone: (row['sender'] as Map?)?['phone'] as String?,
          senderPhotoPath: (row['sender'] as Map?)?['avatar_url'] as String?,
          isUncertain: !mine && completed && ambiguityDetected,
          hasFailed: !mine && status == 'failed',
          isPending: !mine && !completed && status != 'failed',
          sequence: (row['conversation_sequence'] as num).toInt(),
          translationId: tr?['id'] as String?,
          status: mine ? _receiptStatus(effectiveReceipts) : DeliveryStatus.sent,
          deliveredAt: deliveredAt,
          readAt: readAt,
          replyToId: replyId,
          replyPreview: replyPreview,
          replyToSenderName: replyToSenderName,
          createdAt: DateTime.tryParse(row['created_at'] as String? ?? ''),
          isDeleted: deleted,
          clientMessageId: row['client_message_id'] as String?,
          attachmentId: attId,
          attachmentUrl: attUrl,
          attachmentMimeType: attMime,
          attachmentFileName: attName,
        ),
      );
    }

    final orderedMessages = result.reversed.toList();

final rpcPhoneActors = {
  for (final m in events)
    if (m.eventType == 'phone_number_changed' &&
        m.eventActorId != null)
      m.eventActorId!,
};

final extraPhoneEvents = beforeSequence == null
    ? await _peerPhoneChangeEvents(
        conversationId,
        orderedMessages,
        rpcPhoneActors,
      )
    : const <Message>[];

final coveredActors = {
  ...rpcPhoneActors,
  for (final m in extraPhoneEvents)
    if (m.eventActorId != null) m.eventActorId!,
};

    // Drop superseded legacy marker messages if a fresher group_event or
    // privacy_settings notice exists for that same peer.
    final cleanedMessages = coveredActors.isEmpty
        ? orderedMessages
        : orderedMessages
            .where(
              (m) => !(m.eventType == 'phone_number_changed' &&
                  m.eventActorId != null &&
                  coveredActors.contains(m.eventActorId)),
            )
            .toList();

    if (events.isEmpty && extraPhoneEvents.isEmpty) {
      return cleanedMessages;
    }

    final combined = <Message>[
      ...cleanedMessages,
      ...events,
      ...extraPhoneEvents,
    ];
    combined.sort(compareTimelineItems);

    return combined;

  }

  /// Synthesizes in-chat `phone_number_changed` banners for peer members from
  /// `profiles.privacy_settings['phone_change_notice']` so other users see the
  /// notice inside both personal chats and groups without home-list noise.
  Future<List<Message>> _peerPhoneChangeEvents(
    String conversationId,
    List<Message> orderedMessages,
    Set<String> alreadyNotifiedActorIds,
  ) async {
    final uid = userId;
    if (uid == null) {
      return const [];
    }
    try {
      final convRow = await _client
          .from('conversations')
          .select('conversation_type')
          .eq('id', conversationId)
          .maybeSingle();
      final isGroup = convRow?['conversation_type'] == 'group';

      final rows = await _client
          .from('conversation_members')
          .select('user_id, joined_at')
          .eq('conversation_id', conversationId) as List;

      DateTime? myJoinedAt;
      final peerJoinedAt = <String, DateTime?>{};
      for (final dynamic r in rows) {
        final row = r as Map<String, dynamic>;
        final memberId = row['user_id'] as String?;
        if (memberId == null) {
          continue;
        }
        final joined = DateTime.tryParse(row['joined_at'] as String? ?? '');
        if (memberId == uid) {
          myJoinedAt = joined;
        } else if (!alreadyNotifiedActorIds.contains(memberId)) {
          peerJoinedAt[memberId] = joined;
        }
      }

      if (peerJoinedAt.isEmpty) {
        return const [];
      }

      final profRows = await _client
          .from('profiles')
          .select('id, display_name, phone, privacy_settings')
          .inFilter('id', peerJoinedAt.keys.toList()) as List;

      final overrides = await _savedContactsMap();
      final synthesized = <Message>[];
      for (final dynamic r in profRows) {
        final profile = r as Map<String, dynamic>;
        final peerId = profile['id'] as String?;
        if (peerId == null ||
            peerId == uid ||
            alreadyNotifiedActorIds.contains(peerId)) {
          continue;
        }
        final privacy =
            (profile['privacy_settings'] as Map?)?.cast<String, dynamic>();
        final notice =
            (privacy?['phone_change_notice'] as Map?)?.cast<String, dynamic>();
        if (notice == null) {
          continue;
        }
        final newPhone = ((notice['new_phone'] as String?) ?? '').trim();
        if (newPhone.isEmpty) {
          continue;
        }
        final changedAt =
            DateTime.tryParse((notice['changed_at'] as String?) ?? '');
        if (isGroup &&
            myJoinedAt != null &&
            changedAt != null &&
            changedAt.isBefore(
              myJoinedAt.subtract(const Duration(minutes: 10)),
            )) {
          continue;
        }

        final ovName = overrides[peerId]?.name.trim();
        final profName = ((profile['display_name'] as String?) ?? '').trim();
        final metaName = ((notice['actor_name'] as String?) ?? '').trim();
        final resolvedName = (ovName != null && ovName.isNotEmpty)
            ? ovName
            : (profName.isNotEmpty
                ? profName
                : (metaName.isNotEmpty ? metaName : 'Contact'));

        var seq = 0;
        for (final m in orderedMessages) {
          if (changedAt == null ||
              m.createdAt == null ||
              !m.createdAt!.isAfter(changedAt)) {
            if (m.sequence > seq) {
              seq = m.sequence;
            }
          }
        }

        final msg = Message(
          id: 'phone_change_${peerId}_${changedAt?.millisecondsSinceEpoch ?? 0}',
          text: '',
          isOutgoing: false,
          type: MessageType.system,
          sequence: seq,
          createdAt: changedAt,
          eventType: 'phone_number_changed',
          eventActorId: peerId,
          eventActorName: resolvedName,
          eventTargetUserId: peerId,
          eventTargetName: resolvedName,
          eventMetadata: {
            'old_phone': (notice['old_phone'] as String?) ?? '',
            'new_phone': newPhone,
            'actor_name': resolvedName,
          },
        );
        synthesized.add(
          Message(
            id: msg.id,
            text: msg.formatSystemEvent(currentUserId: uid),
            isOutgoing: false,
            type: MessageType.system,
            sequence: msg.sequence,
            createdAt: msg.createdAt,
            eventType: msg.eventType,
            eventActorId: msg.eventActorId,
            eventActorName: msg.eventActorName,
            eventTargetUserId: msg.eventTargetUserId,
            eventTargetName: msg.eventTargetName,
            eventMetadata: msg.eventMetadata,
          ),
        );
      }
      return synthesized;
    } catch (_) {
      return const [];
    }
  }

  DateTime? _extractReceiptTime(
    List<Map<String, dynamic>> receipts,
    String column,
  ) {
    if (receipts.isEmpty) {
      return null;
    }
    if (!receipts.every((r) => r[column] != null)) {
      return null;
    }
    DateTime? latest;
    for (final r in receipts) {
      final parsed = DateTime.tryParse(r[column] as String? ?? '');
      if (parsed != null && (latest == null || parsed.isAfter(latest))) {
        latest = parsed;
      }
    }
    return latest;
  }

  DeliveryStatus _receiptStatus(List<Map<String, dynamic>> receipts) {
    if (receipts.isEmpty) {
      return DeliveryStatus.sent;
    }
    if (receipts.every((r) => r['read_at'] != null)) {
      return DeliveryStatus.read;
    }
    if (receipts.every((r) => r['delivered_at'] != null)) {
      return DeliveryStatus.delivered;
    }
    return DeliveryStatus.sent;
  }

  /// Idempotent: resending with the same [clientMessageId] never duplicates.
  Future<void> sendMessage({
    required String conversationId,
    required String clientMessageId,
    required String text,
    String? replyToId,
    bool encrypt = false,
  }) async {
    final blockStatus = await getDirectBlockStatus(conversationId);
    if (blockStatus.isBlocked) {
      throw Exception('conversation_blocked');
    }

    var outboundText = text;
    if (encrypt &&
        userId != null &&
        text.trim().isNotEmpty &&
        !text.startsWith(Message.phoneChangeMarkerPrefix) &&
        !E2eeService.isEncrypted(text)) {
      try {
        await ensureE2eePublicKey();
        final members = await _client
            .from('conversation_members')
            .select('user_id, profile:profiles(e2ee_public_key)')
            .eq('conversation_id', conversationId)
            .isFilter('left_at', null) as List;
        final recipientKeys = <String, String>{};
        var allMembersHaveKeys = members.isNotEmpty;
        for (final dynamic m in members) {
          final row = m as Map<String, dynamic>;
          final mid = row['user_id'] as String?;
          final pub = ((row['profile'] as Map?)?['e2ee_public_key'] as String?)
              ?.trim();
          if (mid != null && pub != null && pub.isNotEmpty) {
            recipientKeys[mid] = pub;
          } else {
            allMembersHaveKeys = false;
          }
        }
        if (allMembersHaveKeys && recipientKeys.containsKey(userId)) {
          final envelope = await E2eeService.instance.encryptForRecipients(
            plaintext: text,
            recipientPublicKeys: recipientKeys,
          );
          if (envelope != null) {
            outboundText = envelope;
          }
        }
      } catch (_) {
        // Fallback to standard send if key lookup fails so message is never lost.
      }
    }

    await _client.functions.invoke('send-message', body: {
      'conversation_id': conversationId,
      'client_message_id': clientMessageId,
      'text': outboundText,
      if (replyToId != null) 'reply_to_message_id': replyToId,
    });
  }

  /// Sends a photo attachment message: saves the message, uploads image bytes
  /// to the `attachments` storage bucket (falling back to data URI if needed),
  /// and inserts the `message_attachments` row.
  Future<void> sendImageAttachment({
    required String conversationId,
    required String clientMessageId,
    required Uint8List bytes,
    required String fileName,
    required String mimeType,
    String caption = '',
    String? replyToId,
  }) => _sendBinaryAttachment(
    conversationId: conversationId,
    clientMessageId: clientMessageId,
    bytes: bytes,
    fileName: fileName,
    mimeType: mimeType,
    fallbackText: '📷 Photo',
    defaultFileName: 'photo.jpg',
    caption: caption,
    replyToId: replyToId,
  );

  /// Sends a document attachment message: saves the message, uploads file
  /// bytes to `attachments` storage (falling back to data URI if needed), and
  /// inserts the `message_attachments` row.
  Future<void> sendDocumentAttachment({
    required String conversationId,
    required String clientMessageId,
    required Uint8List bytes,
    required String fileName,
    required String mimeType,
    String caption = '',
    String? replyToId,
  }) => _sendBinaryAttachment(
    conversationId: conversationId,
    clientMessageId: clientMessageId,
    bytes: bytes,
    fileName: fileName,
    mimeType: mimeType,
    fallbackText:
        fileName.trim().isNotEmpty ? '📄 ${fileName.trim()}' : '📄 Document',
    defaultFileName: 'document',
    caption: caption,
    replyToId: replyToId,
  );

  Future<void> _sendBinaryAttachment({
    required String conversationId,
    required String clientMessageId,
    required Uint8List bytes,
    required String fileName,
    required String mimeType,
    required String fallbackText,
    required String defaultFileName,
    String caption = '',
    String? replyToId,
  }) async {
    final blockStatus = await getDirectBlockStatus(conversationId);
    if (blockStatus.isBlocked) {
      throw Exception('conversation_blocked');
    }
    final cleanCaption = caption.trim();
    final res = await _client.functions.invoke('send-message', body: {
      'conversation_id': conversationId,
      'client_message_id': clientMessageId,
      'text': cleanCaption.isNotEmpty ? cleanCaption : fallbackText,
      if (replyToId != null) 'reply_to_message_id': replyToId,
    });
    final data = res.data as Map<String, dynamic>?;
    final msg = data?['message'] as Map<String, dynamic>?;
    final messageId = msg?['id'] as String?;
    if (messageId == null || messageId.isEmpty) {
      return;
    }

    final safeName = fileName.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
    final storagePath =
        '$conversationId/$messageId/${safeName.isEmpty ? defaultFileName : safeName}';
    var storedPath = storagePath;
    try {
      await _client.storage.from('attachments').uploadBinary(
            storagePath,
            bytes,
            fileOptions: FileOptions(contentType: mimeType, upsert: true),
          );
    } catch (_) {
      storedPath = 'data:$mimeType;base64,${base64Encode(bytes)}';
    }

    await _client.from('message_attachments').insert({
      'message_id': messageId,
      'storage_path': storedPath,
      'file_name': fileName.isEmpty ? defaultFileName : fileName,
      'mime_type': mimeType,
      'file_size': bytes.length,
    });
  }

  Future<void> markRead(String conversationId, int upToSequence) => _client.rpc(
      'mark_read',
      params: {'p_conversation_id': conversationId, 'p_up_to_sequence': upToSequence});

  Future<void> markDelivered(String conversationId) =>
      _client.rpc('mark_delivered', params: {'p_conversation_id': conversationId});

  Future<void> ensureTranslations(String conversationId) async {
    final uid = userId;
    if (uid == null) {
      return;
    }
    final me = await _myProfile();
    final globalLang = me['preferred_language'] as String;
    final chatLang = await getConversationLanguage(conversationId);
    if (chatLang == null || chatLang == globalLang) {
      await _client.rpc(
        'ensure_translations',
        params: {'p_conversation_id': conversationId},
      );
      return;
    }

    // Check if conversation_members.preferred_language migration is already active.
    var hasMemberColumn = false;
    try {
      await _client
          .from('conversation_members')
          .select('preferred_language')
          .eq('conversation_id', conversationId)
          .eq('user_id', uid)
          .limit(1);
      hasMemberColumn = true;
    } catch (_) {}

    if (hasMemberColumn) {
      await _client.rpc(
        'ensure_translations',
        params: {'p_conversation_id': conversationId},
      );
      return;
    }

    // Fallback when migration isn't deployed yet: temporarily set profile
    // language to enqueue jobs for this chat's target language, then restore.
    await _client
        .from('profiles')
        .update({'preferred_language': chatLang}).eq('id', uid);
    try {
      await _client.rpc(
        'ensure_translations',
        params: {'p_conversation_id': conversationId},
      );
    } finally {
      await _client
          .from('profiles')
          .update({'preferred_language': globalLang}).eq('id', uid);
      _myProfileRow = null;
    }
  }

  /// Asks the server to drain the durable queue. Safe to call any time.
  Future<void> kickTranslations() async {
    try {
      await _client.functions.invoke('process-translation-jobs');
    } catch (_) {
      // Cron also drains the queue; never surface this to the user.
    }
  }

  Future<void> retryTranslation(String translationId) async {
    await _client.functions
        .invoke('retry-translation', body: {'translation_id': translationId});
  }

  /// Sends a short raw audio snippet to the `transcribe-voice` Edge Function
  /// for direct colloquial Sinhala/Tamil/code-mixed transcription, meaning
  /// confirmation, and translation into [targetLanguage].
  Future<VoiceSnippetResult> transcribeVoice({
    required Uint8List audioBytes,
    required String mimeType,
    required String targetLanguage,
    String? conversationId,
  }) async {
    final res = await _client.functions.invoke('transcribe-voice', body: {
      'audio_base64': base64Encode(audioBytes),
      'mime_type': mimeType,
      'target_language': targetLanguage,
      if (conversationId != null && conversationId.isNotEmpty)
        'conversation_id': conversationId,
    });
    final data = res.data;
    if (data is! Map<String, dynamic>) {
      throw Exception('Invalid voice transcription response');
    }
    return VoiceSnippetResult.fromJson(data);
  }

  Future<void> submitFeedback({
    required String translationId,
    required int rating,
    String? correctedTranslation,
    String? feedbackText,
  }) async {
    await _client.from('translation_feedback').insert({
      'user_id': userId,
      'translation_id': translationId,
      'rating': rating,
      if (correctedTranslation != null && correctedTranslation.isNotEmpty)
        'corrected_translation': correctedTranslation,
      if (feedbackText != null && feedbackText.isNotEmpty)
        'feedback_text': feedbackText,
    });
  }

  // -------------------------------------------------------------- realtime

  RealtimeChannel subscribeInbox(void Function() onChange) {
    final channel = _client.channel('inbox:$userId');
    channel.onPostgresChanges(
      event: PostgresChangeEvent.insert,
      schema: 'public',
      table: 'messages',
      callback: (_) => onChange(),
    );
    channel.onPostgresChanges(
      event: PostgresChangeEvent.update,
      schema: 'public',
      table: 'message_translations',
      callback: (_) => onChange(),
    );
    if (userId != null) {
      channel.onPostgresChanges(
        event: PostgresChangeEvent.all,
        schema: 'public',
        table: 'conversation_members',
        filter: PostgresChangeFilter(
          type: PostgresChangeFilterType.eq,
          column: 'user_id',
          value: userId!,
        ),
        callback: (_) => onChange(),
      );
    }
    channel.subscribe();
    return channel;
  }

  /// [onChange] fires on relevant changes to this conversation.
  RealtimeChannel subscribeChat(
    String conversationId,
    void Function() onChange, {
    void Function()? onMembershipChange,
  }) {
    final channel = _client.channel('chat:$conversationId');
    channel.onPostgresChanges(
      event: PostgresChangeEvent.all,
      schema: 'public',
      table: 'messages',
      filter: PostgresChangeFilter(
        type: PostgresChangeFilterType.eq,
        column: 'conversation_id',
        value: conversationId,
      ),
      callback: (_) => onChange(),
    );
    channel.onPostgresChanges(
      event: PostgresChangeEvent.all,
      schema: 'public',
      table: 'group_events',
      filter: PostgresChangeFilter(
        type: PostgresChangeFilterType.eq,
        column: 'conversation_id',
        value: conversationId,
      ),
      callback: (_) => onChange(),
    );
    if (onMembershipChange != null) {
      channel.onPostgresChanges(
        event: PostgresChangeEvent.all,
        schema: 'public',
        table: 'conversation_members',
        filter: PostgresChangeFilter(
          type: PostgresChangeFilterType.eq,
          column: 'conversation_id',
          value: conversationId,
        ),
        callback: (_) => onMembershipChange(),
      );
      channel.onPostgresChanges(
        event: PostgresChangeEvent.all,
        schema: 'public',
        table: 'blocked_users',
        callback: (_) => onMembershipChange(),
      );
    }
    channel.onPostgresChanges(
      event: PostgresChangeEvent.update,
      schema: 'public',
      table: 'message_translations',
      callback: (_) => onChange(),
    );
    channel.onPostgresChanges(
      event: PostgresChangeEvent.update,
      schema: 'public',
      table: 'message_receipts',
      callback: (_) => onChange(),
    );
    var hasConnectedOnce = false;
    channel.subscribe((status, [error]) {
      if (status == RealtimeSubscribeStatus.subscribed) {
        if (hasConnectedOnce) {
          onChange();
        }
        hasConnectedOnce = true;
      }
    });
    return channel;
  }

  final Map<String, ImageTranslationResult> _imageTranslationCache = {};

  /// Reads text in a photo (e.g. Tamil/Sinhala banner, flyer, notice) via
  /// Google Gemini Multimodal Vision (`translate-image` Edge Function) and
  /// translates it into the user's preferred language.
  /// Results are cached locally on device; nothing is persisted in Supabase.
  Future<ImageTranslationResult> translateImage({
    required Uint8List imageBytes,
    required String mimeType,
    String? targetLanguage,
    String? conversationId,
    String? cacheKey,
    bool forceRefresh = false,
  }) async {
    final me = await _myProfile();
    final chatOverrideLang = conversationId != null
        ? await getConversationLanguage(conversationId)
        : null;
    final lang = (targetLanguage != null && targetLanguage.isNotEmpty)
        ? targetLanguage
        : (chatOverrideLang ?? (me['preferred_language'] as String?) ?? 'en');
    final style = (me['preferred_translation_style'] as String?) ?? 'natural';

    final effectiveKey = cacheKey != null && cacheKey.isNotEmpty
        ? 'l2l_img_tr_v2_${cacheKey}_${lang}_$style'
        : null;

    if (!forceRefresh && effectiveKey != null) {
      final mem = _imageTranslationCache[effectiveKey];
      if (mem != null) return mem;
      try {
        final prefs = await SharedPreferences.getInstance();
        final raw = prefs.getString(effectiveKey);
        if (raw != null && raw.isNotEmpty) {
          final cached = ImageTranslationResult.fromJson(
            jsonDecode(raw) as Map<String, dynamic>,
          );
          _imageTranslationCache[effectiveKey] = cached;
          return cached;
        }
      } catch (_) {}
    }

    final res = await _client.functions.invoke(
      'translate-image',
      body: {
        'image_base64': base64Encode(imageBytes),
        'mime_type': mimeType.startsWith('image/') ? mimeType : 'image/jpeg',
        'target_language': lang,
        'translation_style': style,
      },
    );
    final data = res.data;
    if (data is! Map) {
      throw Exception('invalid_image_translation_response');
    }
    final result = ImageTranslationResult.fromJson(
      data.cast<String, dynamic>(),
    );

    if (effectiveKey != null) {
      _imageTranslationCache[effectiveKey] = result;
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString(effectiveKey, jsonEncode(result.toJson()));
      } catch (_) {}
    }
    return result;
  }

  Future<void> removeChannel(RealtimeChannel channel) =>
      _client.removeChannel(channel);
}
