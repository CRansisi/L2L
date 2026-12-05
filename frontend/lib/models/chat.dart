class Chat {
  const Chat({
    required this.id,
    required this.name,
    this.photoPath,
    this.lastMessage,
    this.unreadCount = 0,
    this.isFavourite = false,
    this.isGroup = false,
  });

  final String id;
  final String name;
  final String? photoPath;
  final String? lastMessage;
  final int unreadCount;
  final bool isFavourite;
  final bool isGroup;

  Chat copyWith({
    String? name,
    String? photoPath,
    bool clearPhotoPath = false,
    String? lastMessage,
    bool clearLastMessage = false,
    int? unreadCount,
    bool? isFavourite,
    bool? isGroup,
  }) {
    return Chat(
      id: id,
      name: name ?? this.name,
      photoPath: clearPhotoPath ? null : (photoPath ?? this.photoPath),
      lastMessage: clearLastMessage ? null : (lastMessage ?? this.lastMessage),
      unreadCount: unreadCount ?? this.unreadCount,
      isFavourite: isFavourite ?? this.isFavourite,
      isGroup: isGroup ?? this.isGroup,
    );
  }
}
