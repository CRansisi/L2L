import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../../models/chat.dart';
import '../../models/message.dart';

/// Persistent on-device cache for the chat list and recent messages per chat.
///
/// Survives app restarts, phone shutdowns, and offline (no-data) mode so recent
/// conversations and messages appear immediately like WhatsApp while Supabase
/// refreshes in the background.
class ChatLocalCache {
  ChatLocalCache._();

  static const int maxCachedMessagesPerChat = 40;
  static const String _chatsPrefix = 'l2l_cache_chats_v1_';
  static const String _msgsPrefix = 'l2l_cache_msgs_v1_';

  static Future<List<Chat>?> loadChats(String userId) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString('$_chatsPrefix$userId');
      if (raw == null || raw.isEmpty) return null;
      final list = jsonDecode(raw) as List<dynamic>;
      return list
          .whereType<Map<String, dynamic>>()
          .map(_chatFromJson)
          .toList();
    } catch (_) {
      return null;
    }
  }

  static Future<void> saveChats(String userId, List<Chat> chats) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final encoded = jsonEncode(chats.map(_chatToJson).toList());
      await prefs.setString('$_chatsPrefix$userId', encoded);
    } catch (_) {}
  }

  static Future<List<Message>?> loadMessages(
    String userId,
    String chatId,
  ) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString('$_msgsPrefix${userId}_$chatId');
      if (raw == null || raw.isEmpty) return null;
      final list = jsonDecode(raw) as List<dynamic>;
      return list
          .whereType<Map<String, dynamic>>()
          .map(_messageFromJson)
          .toList();
    } catch (_) {
      return null;
    }
  }

  static Future<void> saveMessages(
    String userId,
    String chatId,
    List<Message> messages,
  ) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final slice = messages.length > maxCachedMessagesPerChat
          ? messages.sublist(messages.length - maxCachedMessagesPerChat)
          : messages;
      final encoded = jsonEncode(slice.map(_messageToJson).toList());
      await prefs.setString('$_msgsPrefix${userId}_$chatId', encoded);
    } catch (_) {}
  }

  static Future<void> clearChatMessages(String userId, String chatId) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove('$_msgsPrefix${userId}_$chatId');
    } catch (_) {}
  }

  static String? _safeCacheUrl(String? url) {
    if (url == null || url.isEmpty) return null;
    // Avoid storing huge base64 data URIs inside SharedPreferences.
    if (url.startsWith('data:') && url.length > 32768) return null;
    return url;
  }

  static Map<String, dynamic> _chatToJson(Chat c) => {
        'id': c.id,
        'name': c.name,
        if (_safeCacheUrl(c.photoPath) != null)
          'photoPath': _safeCacheUrl(c.photoPath),
        if (c.lastMessage != null) 'lastMessage': c.lastMessage,
        if (c.lastMessageAt != null)
          'lastMessageAt': c.lastMessageAt!.toIso8601String(),
        if (c.otherUserId != null) 'otherUserId': c.otherUserId,
        if (c.otherUserPhone != null) 'otherUserPhone': c.otherUserPhone,
        if (c.lastMessageSenderId != null)
          'lastMessageSenderId': c.lastMessageSenderId,
        if (c.lastMessageSenderName != null)
          'lastMessageSenderName': c.lastMessageSenderName,
        if (c.lastMessageAttachmentMimeType != null)
          'lastMessageAttachmentMimeType': c.lastMessageAttachmentMimeType,
        if (c.lastMessageAttachmentFileName != null)
          'lastMessageAttachmentFileName': c.lastMessageAttachmentFileName,
        'unreadCount': c.unreadCount,
        'isFavourite': c.isFavourite,
        'isGroup': c.isGroup,
        'isPinned': c.isPinned,
        'isMuted': c.isMuted,
      };

  static Chat _chatFromJson(Map<String, dynamic> j) => Chat(
        id: j['id'] as String? ?? '',
        name: j['name'] as String? ?? '',
        photoPath: j['photoPath'] as String?,
        lastMessage: j['lastMessage'] as String?,
        lastMessageAt: j['lastMessageAt'] is String
            ? DateTime.tryParse(j['lastMessageAt'] as String)
            : null,
        otherUserId: j['otherUserId'] as String?,
        otherUserPhone: j['otherUserPhone'] as String?,
        lastMessageSenderId: j['lastMessageSenderId'] as String?,
        lastMessageSenderName: j['lastMessageSenderName'] as String?,
        lastMessageAttachmentMimeType:
            j['lastMessageAttachmentMimeType'] as String?,
        lastMessageAttachmentFileName:
            j['lastMessageAttachmentFileName'] as String?,
        unreadCount: (j['unreadCount'] as num?)?.toInt() ?? 0,
        isFavourite: j['isFavourite'] == true,
        isGroup: j['isGroup'] == true,
        isPinned: j['isPinned'] == true,
        isMuted: j['isMuted'] == true,
      );

  static Map<String, dynamic> _messageToJson(Message m) => {
        'id': m.id,
        'text': m.text,
        'isOutgoing': m.isOutgoing,
        'type': m.type.name,
        if (m.originalText != null) 'originalText': m.originalText,
        if (m.sourceLanguage != null) 'sourceLanguage': m.sourceLanguage,
        if (m.senderId != null) 'senderId': m.senderId,
        if (m.senderName != null) 'senderName': m.senderName,
        if (m.senderPhone != null) 'senderPhone': m.senderPhone,
        if (_safeCacheUrl(m.senderPhotoPath) != null)
          'senderPhotoPath': _safeCacheUrl(m.senderPhotoPath),
        'isUncertain': m.isUncertain,
        'hasFailed': m.hasFailed,
        'isPending': m.isPending,
        'sequence': m.sequence,
        if (m.translationId != null) 'translationId': m.translationId,
        'status': m.status.name,
        if (m.deliveredAt != null)
          'deliveredAt': m.deliveredAt!.toIso8601String(),
        if (m.readAt != null) 'readAt': m.readAt!.toIso8601String(),
        if (m.replyToId != null) 'replyToId': m.replyToId,
        if (m.replyPreview != null) 'replyPreview': m.replyPreview,
        if (m.replyToSenderName != null)
          'replyToSenderName': m.replyToSenderName,
        if (m.createdAt != null) 'createdAt': m.createdAt!.toIso8601String(),
        'isDeleted': m.isDeleted,
        if (m.clientMessageId != null) 'clientMessageId': m.clientMessageId,
        if (m.attachmentId != null) 'attachmentId': m.attachmentId,
        if (_safeCacheUrl(m.attachmentUrl) != null)
          'attachmentUrl': _safeCacheUrl(m.attachmentUrl),
        if (m.attachmentMimeType != null)
          'attachmentMimeType': m.attachmentMimeType,
        if (m.attachmentFileName != null)
          'attachmentFileName': m.attachmentFileName,
        if (m.eventType != null) 'eventType': m.eventType,
        if (m.eventActorId != null) 'eventActorId': m.eventActorId,
        if (m.eventActorName != null) 'eventActorName': m.eventActorName,
        if (m.eventTargetUserId != null)
          'eventTargetUserId': m.eventTargetUserId,
        if (m.eventTargetName != null) 'eventTargetName': m.eventTargetName,
        if (m.eventMetadata.isNotEmpty) 'eventMetadata': m.eventMetadata,
      };

  static Message _messageFromJson(Map<String, dynamic> j) => Message(
        id: j['id'] as String? ?? '',
        text: j['text'] as String? ?? '',
        isOutgoing: j['isOutgoing'] == true,
        type: MessageType.values.firstWhere(
          (v) => v.name == j['type'],
          orElse: () => MessageType.text,
        ),
        originalText: j['originalText'] as String?,
        sourceLanguage: j['sourceLanguage'] as String?,
        senderId: j['senderId'] as String?,
        senderName: j['senderName'] as String?,
        senderPhone: j['senderPhone'] as String?,
        senderPhotoPath: j['senderPhotoPath'] as String?,
        isUncertain: j['isUncertain'] == true,
        hasFailed: j['hasFailed'] == true,
        isPending: j['isPending'] == true,
        sequence: (j['sequence'] as num?)?.toInt() ?? 0,
        translationId: j['translationId'] as String?,
        status: DeliveryStatus.values.firstWhere(
          (v) => v.name == j['status'],
          orElse: () => DeliveryStatus.sent,
        ),
        deliveredAt: j['deliveredAt'] is String
            ? DateTime.tryParse(j['deliveredAt'] as String)
            : null,
        readAt: j['readAt'] is String
            ? DateTime.tryParse(j['readAt'] as String)
            : null,
        replyToId: j['replyToId'] as String?,
        replyPreview: j['replyPreview'] as String?,
        replyToSenderName: j['replyToSenderName'] as String?,
        createdAt: j['createdAt'] is String
            ? DateTime.tryParse(j['createdAt'] as String)
            : null,
        isDeleted: j['isDeleted'] == true,
        clientMessageId: j['clientMessageId'] as String?,
        attachmentId: j['attachmentId'] as String?,
        attachmentUrl: j['attachmentUrl'] as String?,
        attachmentMimeType: j['attachmentMimeType'] as String?,
        attachmentFileName: j['attachmentFileName'] as String?,
        eventType: j['eventType'] as String?,
        eventActorId: j['eventActorId'] as String?,
        eventActorName: j['eventActorName'] as String?,
        eventTargetUserId: j['eventTargetUserId'] as String?,
        eventTargetName: j['eventTargetName'] as String?,
        eventMetadata: (j['eventMetadata'] as Map?)?.cast<String, dynamic>() ??
            const {},
      );
}
