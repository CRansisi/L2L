enum DeliveryStatus { sending, sent, delivered, read, failed }

enum MessageType { text, system }

class Message {
  const Message({
    required this.id,
    required this.text,
    required this.isOutgoing,
    this.type = MessageType.text,
    this.originalText,
    this.sourceLanguage,
    this.senderId,
    this.senderName,
    this.senderPhone,
    this.senderPhotoPath,
    this.isUncertain = false,
    this.hasFailed = false,
    this.isPending = false,
    this.sequence = 0,
    this.translationId,
    this.status = DeliveryStatus.sent,
    this.deliveredAt,
    this.readAt,
    this.replyToId,
    this.replyPreview,
    this.replyToSenderName,
    this.createdAt,
    this.isDeleted = false,
    this.clientMessageId,
    this.attachmentId,
    this.attachmentUrl,
    this.attachmentMimeType,
    this.attachmentFileName,
    this.eventType,
    this.eventActorId,
    this.eventActorName,
    this.eventTargetUserId,
    this.eventTargetName,
    this.eventMetadata = const {},
  });

  final String id;
  final String text;
  final bool isOutgoing;
  final MessageType type;
  final String? originalText;
  final String? sourceLanguage;
  final String? senderId;
  final String? senderName;
  final String? senderPhone;
  final String? senderPhotoPath;
  final bool isUncertain;
  final bool hasFailed;

  /// Translation for the reader's language is still being produced.
  final bool isPending;
  final int sequence;
  final String? translationId;
  final DeliveryStatus status;
  final DateTime? deliveredAt;
  final DateTime? readAt;
  final String? replyToId;
  final String? replyPreview;
  final String? replyToSenderName;
  final DateTime? createdAt;
  final bool isDeleted;
  final String? clientMessageId;
  final String? attachmentId;
  final String? attachmentUrl;
  final String? attachmentMimeType;
  final String? attachmentFileName;
  final String? eventType;
  final String? eventActorId;
  final String? eventActorName;
  final String? eventTargetUserId;
  final String? eventTargetName;
  final Map<String, dynamic> eventMetadata;

  bool get isSystemEvent => type == MessageType.system;

  String formatSystemEvent({String? currentUserId}) {
    final typeName = eventType;
    if (typeName == null || typeName.isEmpty) {
      return text;
    }
    final actorIsMe =
        currentUserId != null && eventActorId != null && eventActorId == currentUserId;
    final targetIsMe = currentUserId != null &&
        eventTargetUserId != null &&
        eventTargetUserId == currentUserId;

    String resolveName(String? liveName, dynamic metaName, String fallback) {
      final live = liveName?.trim();
      if (live != null && live.isNotEmpty) {
        return live;
      }
      if (metaName is String && metaName.trim().isNotEmpty) {
        return metaName.trim();
      }
      return fallback;
    }

    final actor = actorIsMe
        ? 'You'
        : resolveName(eventActorName, eventMetadata['actor_name'], 'Someone');
    final targetSubject = targetIsMe
        ? 'You'
        : resolveName(eventTargetName, eventMetadata['target_name'], 'Someone');
    final targetObject = targetIsMe
        ? 'you'
        : resolveName(eventTargetName, eventMetadata['target_name'], 'a member');

    switch (typeName) {
      case 'group_created':
        return '$actor created the group';
      case 'member_added':
        return '$actor added $targetObject';
      case 'member_joined_invite':
        final joiner = (eventTargetUserId != null || eventTargetName != null)
            ? targetSubject
            : actor;
        return '$joiner joined using a group invite link';
      case 'member_left':
        final leaver = (eventTargetUserId != null || eventTargetName != null)
            ? targetSubject
            : actor;
        return '$leaver left';
      case 'member_removed':
        return '$actor removed $targetObject';
      case 'member_promoted':
        return '$actor made $targetObject an admin';
      case 'member_demoted':
        return '$actor removed $targetObject as admin';
      case 'group_name_changed':
        final rawNewName = eventMetadata['new_name'];
        final newName =
            rawNewName is String ? rawNewName.trim() : '';
        if (newName.isNotEmpty) {
          return '$actor changed the group name to "$newName"';
        }
        return '$actor changed the group name';
      case 'group_description_changed':
        return '$actor updated the group description';
      default:
        return text;
    }
  }

  Message copyWith({DeliveryStatus? status}) => Message(
        id: id,
        text: text,
        isOutgoing: isOutgoing,
        type: type,
        originalText: originalText,
        sourceLanguage: sourceLanguage,
        senderId: senderId,
        senderName: senderName,
        senderPhone: senderPhone,
        senderPhotoPath: senderPhotoPath,
        isUncertain: isUncertain,
        hasFailed: hasFailed,
        isPending: isPending,
        sequence: sequence,
        translationId: translationId,
        status: status ?? this.status,
        deliveredAt: deliveredAt,
        readAt: readAt,
        replyToId: replyToId,
        replyPreview: replyPreview,
        replyToSenderName: replyToSenderName,
        createdAt: createdAt,
        isDeleted: isDeleted,
        clientMessageId: clientMessageId,
        attachmentId: attachmentId,
        attachmentUrl: attachmentUrl,
        attachmentMimeType: attachmentMimeType,
        attachmentFileName: attachmentFileName,
        eventType: eventType,
        eventActorId: eventActorId,
        eventActorName: eventActorName,
        eventTargetUserId: eventTargetUserId,
        eventTargetName: eventTargetName,
        eventMetadata: eventMetadata,
      );
}
