enum StorageCategory {
  messages('Messages'),
  images('Images'),
  videos('Videos'),
  documents('Documents'),
  voice('Voice messages');

  const StorageCategory(this.label);

  final String label;
}

class ChatStorageItem {
  const ChatStorageItem({
    required this.id,
    required this.category,
    required this.title,
    required this.bytes,
    this.subtitle,
  });

  final String id;
  final StorageCategory category;
  final String title;
  final int bytes;
  final String? subtitle;
}

class ChatStorageInfo {
  const ChatStorageInfo({
    required this.chatId,
    required this.chatName,
    this.photoPath,
    this.isGroup = false,
    this.messageCount = 0,
    this.messageBytes = 0,
    this.imageCount = 0,
    this.imageBytes = 0,
    this.videoCount = 0,
    this.videoBytes = 0,
    this.documentCount = 0,
    this.documentBytes = 0,
    this.voiceCount = 0,
    this.voiceBytes = 0,
    this.items = const [],
  });

  final String chatId;
  final String chatName;
  final String? photoPath;
  final bool isGroup;
  final int messageCount;
  final int messageBytes;
  final int imageCount;
  final int imageBytes;
  final int videoCount;
  final int videoBytes;
  final int documentCount;
  final int documentBytes;
  final int voiceCount;
  final int voiceBytes;
  final List<ChatStorageItem> items;

  int get totalBytes =>
      messageBytes + imageBytes + videoBytes + documentBytes + voiceBytes;

  int bytesFor(StorageCategory category) {
    switch (category) {
      case StorageCategory.messages:
        return messageBytes;
      case StorageCategory.images:
        return imageBytes;
      case StorageCategory.videos:
        return videoBytes;
      case StorageCategory.documents:
        return documentBytes;
      case StorageCategory.voice:
        return voiceBytes;
    }
  }

  int countFor(StorageCategory category) {
    switch (category) {
      case StorageCategory.messages:
        return messageCount;
      case StorageCategory.images:
        return imageCount;
      case StorageCategory.videos:
        return videoCount;
      case StorageCategory.documents:
        return documentCount;
      case StorageCategory.voice:
        return voiceCount;
    }
  }

  ChatStorageInfo clearingCategories(Set<StorageCategory> categories) {
    if (categories.isEmpty) {
      return this;
    }
    final clearMessages = categories.contains(StorageCategory.messages);
    final clearImages = categories.contains(StorageCategory.images);
    final clearVideos = categories.contains(StorageCategory.videos);
    final clearDocs = categories.contains(StorageCategory.documents);
    final clearVoice = categories.contains(StorageCategory.voice);

    return ChatStorageInfo(
      chatId: chatId,
      chatName: chatName,
      photoPath: photoPath,
      isGroup: isGroup,
      messageCount: clearMessages ? 0 : messageCount,
      messageBytes: clearMessages ? 0 : messageBytes,
      imageCount: clearImages ? 0 : imageCount,
      imageBytes: clearImages ? 0 : imageBytes,
      videoCount: clearVideos ? 0 : videoCount,
      videoBytes: clearVideos ? 0 : videoBytes,
      documentCount: clearDocs ? 0 : documentCount,
      documentBytes: clearDocs ? 0 : documentBytes,
      voiceCount: clearVoice ? 0 : voiceCount,
      voiceBytes: clearVoice ? 0 : voiceBytes,
      items: items
          .where((item) => !categories.contains(item.category))
          .toList(),
    );
  }

  static String formatBytes(int bytes) {
    if (bytes <= 0) {
      return '0 B';
    }
    if (bytes < 1024) {
      return '$bytes B';
    }
    final kb = bytes / 1024;
    if (kb < 1024) {
      return '${kb.toStringAsFixed(kb >= 10 ? 0 : 1)} KB';
    }
    final mb = kb / 1024;
    if (mb < 1024) {
      return '${mb.toStringAsFixed(mb >= 10 ? 1 : 2)} MB';
    }
    final gb = mb / 1024;
    return '${gb.toStringAsFixed(2)} GB';
  }
}
