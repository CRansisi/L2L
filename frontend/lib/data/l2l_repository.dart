import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/constants/app_languages.dart';
import '../models/app_settings.dart';
import '../models/chat.dart';
import '../models/chat_storage_info.dart';
import '../models/contact.dart';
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
  });

  final String conversationId;
  final String name;
  final int memberCount;
  final bool isMember;
  final String? description;
  final String? avatarUrl;
  final DateTime? expiresAt;
}

/// All Supabase access lives here so screens and providers stay backend-agnostic.
class L2LRepository {
  L2LRepository(this._client);

  final SupabaseClient _client;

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

  Future<void> updateProfile({
    required String name,
    required String? languageCode,
    String? phone,
    String? avatarUrl,
    bool updateAvatar = false,
  }) async {
    await _client.from('profiles').update({
      'display_name': name,
      if (languageCode != null) 'preferred_language': languageCode,
      if (phone != null) 'phone': phone,
      if (updateAvatar) 'avatar_url': avatarUrl,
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
    final privacy = {
      ...((row['privacy_settings'] as Map?)?.cast<String, dynamic>() ??
          const <String, dynamic>{}),
      'share_new_number': shareWithContacts,
    };
    await _client.from('profiles').update({
      'phone': newPhoneE164,
      'privacy_settings': privacy,
    }).eq('id', uid);
    try {
      await _client.auth.updateUser(
        UserAttributes(data: {'phone': newPhoneE164}),
      );
    } catch (_) {
      // Metadata sync is best-effort; profiles.phone is authoritative.
    }
    _myProfileRow = null;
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
  }) async {
    var query = _client
        .from('messages')
        .select(
          'id, original_text, conversation_sequence, deleted_at, '
          'message_translations(translated_text), '
          'message_attachments(id, file_name, mime_type, file_size)',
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
          ),
        );
      }

      final attachments = (row['message_attachments'] as List?)
              ?.cast<Map<String, dynamic>>() ??
          const [];
      for (final att in attachments) {
        final mime = ((att['mime_type'] as String?) ?? '').toLowerCase();
        final fileName = (att['file_name'] as String?) ?? 'Attachment';
        final size = (att['file_size'] as num?)?.toInt() ?? 0;
        final category = _categoryForMime(mime);
        if (clearedCategories.contains(category)) {
          continue;
        }
        items.add(
          ChatStorageItem(
            id: att['id'] as String,
            category: category,
            title: fileName,
            bytes: size,
            subtitle: mime,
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

  Future<List<Chat>> listConversations() async {
    final rows = await _client.rpc('list_conversations') as List;
    return rows.map((dynamic r) {
      final row = r as Map<String, dynamic>;
      return Chat(
        id: row['id'] as String,
        name: (row['name'] as String?) ?? '',
        photoPath: row['avatar_url'] as String?,
        lastMessage: row['last_message_text'] as String?,
        unreadCount: (row['unread_count'] as num?)?.toInt() ?? 0,
        isFavourite: row['is_favourite'] as bool? ?? false,
        isGroup: row['conversation_type'] == 'group',
      );
    }).toList();
  }

  Future<List<Contact>> searchUsers([String query = '']) async {
    final rows = await _client
        .rpc('search_users', params: {'p_query': query, 'p_limit': 100}) as List;
    return rows
        .map((dynamic r) => Contact(
              id: (r as Map<String, dynamic>)['id'] as String,
              name: (r['display_name'] as String?) ?? '',
              photoPath: r['avatar_url'] as String?,
            ))
        .toList();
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
  }) =>
      _client.rpc('update_group', params: {
        'p_conversation_id': conversationId,
        'p_name': name,
        if (description != null) 'p_description': description,
        if (avatarUrl != null) 'p_avatar_url': avatarUrl,
      });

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

      return rows.map((dynamic r) {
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
    final me = await _myProfile();
    final lang = me['preferred_language'] as String;
    final style = me['preferred_translation_style'] as String;
    var query = _client.from('messages').select(
          'id, sender_id, original_text, detected_language, conversation_sequence, '
          'created_at, deleted_at, reply_to_message_id, revision, client_message_id, '
          'sender:profiles(display_name, phone, avatar_url), '
          'message_translations(id, message_revision, target_language, translation_style, '
          'translated_text, translation_status, ambiguity_detected), '
          'message_receipts(user_id, delivered_at, read_at)',
        ).eq('conversation_id', conversationId);
    if (beforeSequence != null) {
      query = query.lt('conversation_sequence', beforeSequence);
    }
    final rows = await query
        .order('conversation_sequence', ascending: false)
        .limit(limit) as List;

    // Resolve reply previews from the same page (fall back to a lookup).
    final byId = <String, Map<String, dynamic>>{
      for (final r in rows) (r as Map<String, dynamic>)['id'] as String: r,
    };
    final missing = <String>{
      for (final r in rows)
        if (r['reply_to_message_id'] != null &&
            !byId.containsKey(r['reply_to_message_id']))
          r['reply_to_message_id'] as String,
    };
    if (missing.isNotEmpty) {
      final extra = await _client
          .from('messages')
          .select(
            'id, sender_id, original_text, revision, '
            'sender:profiles(display_name, phone), '
            'message_translations(target_language, translation_style, '
            'translation_status, translated_text, message_revision)',
          )
          .inFilter('id', missing.toList()) as List;
      for (final r in extra) {
        byId[(r as Map<String, dynamic>)['id'] as String] = r;
      }
    }

    final result = rows.map((dynamic r) {
      final row = r as Map<String, dynamic>;
      final mine = row['sender_id'] == userId;
      final deleted = row['deleted_at'] != null;
      final original = row['original_text'] as String;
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
      final status = tr?['translation_status'] as String?;
      final translated = tr?['translated_text'] as String?;
      final completed = status == 'completed' && (translated?.isNotEmpty ?? false);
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

      return Message(
        id: row['id'] as String,
        text: deleted
            ? ''
            : mine
                ? original
                : (completed ? translated! : original),
        isOutgoing: mine,
        originalText: original,
        sourceLanguage: AppLanguages.byCode(row['detected_language'] as String?)
                ?.name ??
            (row['detected_language'] as String?) ??
            '',
        senderId: row['sender_id'] as String?,
        senderName: (row['sender'] as Map?)?['display_name'] as String?,
        senderPhone: (row['sender'] as Map?)?['phone'] as String?,
        senderPhotoPath: (row['sender'] as Map?)?['avatar_url'] as String?,
        isUncertain: !mine && completed && (tr?['ambiguity_detected'] == true),
        hasFailed: !mine && status == 'failed',
        isPending: !mine && !completed && status != 'failed',
        sequence: (row['conversation_sequence'] as num).toInt(),
        translationId: tr?['id'] as String?,
        status: mine
            ? _receiptStatus(
                (row['message_receipts'] as List?)?.cast<Map<String, dynamic>>() ??
                    const [])
            : DeliveryStatus.sent,
        replyToId: replyId,
        replyPreview: replyPreview,
        replyToSenderName: replyToSenderName,
        createdAt: DateTime.tryParse(row['created_at'] as String? ?? ''),
        isDeleted: deleted,
        clientMessageId: row['client_message_id'] as String?,
      );
    }).toList();
    final orderedMessages = result.reversed.toList();
    final hasFullMessagePage = rows.length >= limit;
    final minSeq = hasFullMessagePage && orderedMessages.isNotEmpty
        ? orderedMessages.first.sequence
        : null;
    final events = await fetchGroupEvents(
      conversationId,
      minSequence: minSeq,
      beforeSequence: beforeSequence,
      limit: limit,
    );
    if (events.isEmpty) {
      return orderedMessages;
    }
    final combined = <Message>[...orderedMessages, ...events];
    combined.sort(compareTimelineItems);
    return combined;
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
  }) async {
    await _client.functions.invoke('send-message', body: {
      'conversation_id': conversationId,
      'client_message_id': clientMessageId,
      'text': text,
      if (replyToId != null) 'reply_to_message_id': replyToId,
    });
  }

  Future<void> markRead(String conversationId, int upToSequence) => _client.rpc(
      'mark_read',
      params: {'p_conversation_id': conversationId, 'p_up_to_sequence': upToSequence});

  Future<void> markDelivered(String conversationId) =>
      _client.rpc('mark_delivered', params: {'p_conversation_id': conversationId});

  Future<void> ensureTranslations(String conversationId) => _client.rpc(
      'ensure_translations', params: {'p_conversation_id': conversationId});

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
    for (final table in const [
      'messages',
      'message_translations',
      'conversation_members',
    ]) {
      channel.onPostgresChanges(
        event: PostgresChangeEvent.all,
        schema: 'public',
        table: table,
        callback: (_) => onChange(),
      );
    }
    channel.subscribe();
    return channel;
  }

  /// [onChange] fires on any relevant change and again after every (re)connect so
  /// missed messages are always re-synced from the database.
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
    }
    for (final table in const ['message_translations', 'message_receipts']) {
      channel.onPostgresChanges(
        event: PostgresChangeEvent.all,
        schema: 'public',
        table: table,
        callback: (_) => onChange(),
      );
    }
    channel.subscribe((status, [error]) {
      if (status == RealtimeSubscribeStatus.subscribed) {
        onChange();
      }
    });
    return channel;
  }

  Future<void> removeChannel(RealtimeChannel channel) =>
      _client.removeChannel(channel);
}
