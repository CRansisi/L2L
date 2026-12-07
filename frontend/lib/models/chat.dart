class Chat {
  const Chat({
    required this.id,
    required this.name,
    this.photoPath,
    this.lastMessage,
    this.lastMessageAt,
    this.otherUserId,
    this.otherUserPhone,
    this.lastMessageSenderId,
    this.lastMessageSenderName,
    this.lastMessageAttachmentMimeType,
    this.lastMessageAttachmentFileName,
    this.unreadCount = 0,
    this.isFavourite = false,
    this.isGroup = false,
    this.isPinned = false,
    this.isMuted = false,
  });

  final String id;
  final String name;
  final String? photoPath;
  final String? lastMessage;
  final DateTime? lastMessageAt;
  final String? otherUserId;
  final String? otherUserPhone;
  final String? lastMessageSenderId;
  final String? lastMessageSenderName;
  final String? lastMessageAttachmentMimeType;
  final String? lastMessageAttachmentFileName;
  final int unreadCount;
  final bool isFavourite;
  final bool isGroup;
  final bool isPinned;
  final bool isMuted;

  Chat copyWith({
    String? name,
    String? photoPath,
    bool clearPhotoPath = false,
    String? lastMessage,
    bool clearLastMessage = false,
    DateTime? lastMessageAt,
    bool clearLastMessageAt = false,
    String? otherUserId,
    String? otherUserPhone,
    String? lastMessageSenderId,
    String? lastMessageSenderName,
    bool clearLastMessageSenderName = false,
    String? lastMessageAttachmentMimeType,
    String? lastMessageAttachmentFileName,
    bool clearLastMessageAttachment = false,
    int? unreadCount,
    bool? isFavourite,
    bool? isGroup,
    bool? isPinned,
    bool? isMuted,
  }) {
    return Chat(
      id: id,
      name: name ?? this.name,
      photoPath: clearPhotoPath ? null : (photoPath ?? this.photoPath),
      lastMessage: clearLastMessage ? null : (lastMessage ?? this.lastMessage),
      lastMessageAt:
          clearLastMessageAt ? null : (lastMessageAt ?? this.lastMessageAt),
      otherUserId: otherUserId ?? this.otherUserId,
      otherUserPhone: otherUserPhone ?? this.otherUserPhone,
      lastMessageSenderId: lastMessageSenderId ?? this.lastMessageSenderId,
      lastMessageSenderName: clearLastMessageSenderName
          ? null
          : (lastMessageSenderName ?? this.lastMessageSenderName),
      lastMessageAttachmentMimeType: clearLastMessageAttachment
          ? null
          : (lastMessageAttachmentMimeType ??
              this.lastMessageAttachmentMimeType),
      lastMessageAttachmentFileName: clearLastMessageAttachment
          ? null
          : (lastMessageAttachmentFileName ??
              this.lastMessageAttachmentFileName),
      unreadCount: unreadCount ?? this.unreadCount,
      isFavourite: isFavourite ?? this.isFavourite,
      isGroup: isGroup ?? this.isGroup,
      isPinned: isPinned ?? this.isPinned,
      isMuted: isMuted ?? this.isMuted,
    );
  }
}
