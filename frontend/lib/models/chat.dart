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
}
