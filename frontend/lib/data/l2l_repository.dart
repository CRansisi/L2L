import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/constants/app_languages.dart';
import '../models/app_settings.dart';
import '../models/chat.dart';
import '../models/contact.dart';
import '../models/message.dart';
import '../models/user_profile.dart';
import '../models/voice_snippet.dart';

class GroupMember {
  const GroupMember({
    required this.userId,
    required this.name,
    required this.role,
  });

  final String userId;
  final String name;
  final String role;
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
        phone: ((row['phone'] as String?) ?? '').replaceFirst('+94', ''),
        photoPath: row['avatar_url'] as String?,
        preferredLanguage:
            AppLanguages.byCode(row['preferred_language'] as String?),
      ),
      AppSettings(
        showOriginalByDefault: privacy['show_original'] as bool? ?? false,
        messageNotifications: privacy['message_notifications'] as bool? ?? true,
        notificationSound: privacy['notification_sound'] as bool? ?? true,
        translatedPreview: privacy['translated_preview'] as bool? ?? true,
      ),
    );
  }

  Future<void> updateProfile({
    required String name,
    required String? languageCode,
  }) async {
    await _client.from('profiles').update({
      'display_name': name,
      if (languageCode != null) 'preferred_language': languageCode,
    }).eq('id', userId!);
    _myProfileRow = null;
  }

  Future<void> saveSettings(AppSettings settings) async {
    final row = await _myProfile();
    final privacy = {
      ...((row['privacy_settings'] as Map?)?.cast<String, dynamic>() ??
          const <String, dynamic>{}),
      'show_original': settings.showOriginalByDefault,
      'message_notifications': settings.messageNotifications,
      'notification_sound': settings.notificationSound,
      'translated_preview': settings.translatedPreview,
    };
    await _client
        .from('profiles')
        .update({'privacy_settings': privacy}).eq('id', userId!);
    _myProfileRow = null;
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

  Future<List<GroupMember>> groupMembers(String conversationId) async {
    final rows = await _client
        .from('conversation_members')
        .select('user_id, role, profile:profiles(display_name)')
        .eq('conversation_id', conversationId)
        .isFilter('left_at', null);
    return (rows as List)
        .map((dynamic r) => GroupMember(
              userId: (r as Map<String, dynamic>)['user_id'] as String,
              name: ((r['profile'] as Map?)?['display_name'] as String?) ?? '',
              role: r['role'] as String,
            ))
        .toList();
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

  Future<void> setFavourite(String conversationId, bool value) => _client
      .from('conversation_members')
      .update({'is_favourite': value})
      .eq('conversation_id', conversationId)
      .eq('user_id', userId!)
      .isFilter('left_at', null);

  // -------------------------------------------------------------- messages

  static const pageSize = 40;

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
          'sender:profiles(display_name), '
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
          .select('id, original_text')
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
      final replyOriginal = replyId == null
          ? null
          : (byId[replyId]?['original_text'] as String?);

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
        senderName: (row['sender'] as Map?)?['display_name'] as String?,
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
        replyPreview: replyOriginal,
        createdAt: DateTime.tryParse(row['created_at'] as String? ?? ''),
        isDeleted: deleted,
        clientMessageId: row['client_message_id'] as String?,
      );
    }).toList();
    return result.reversed.toList();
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
  RealtimeChannel subscribeChat(String conversationId, void Function() onChange) {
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
