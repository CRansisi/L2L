import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/chat.dart';
import '../models/chat_storage_info.dart';
import 'backend_providers.dart';
import 'chats_provider.dart';

class StorageState {
  const StorageState({
    this.chats = const [],
    this.isLoading = false,
  });

  final List<ChatStorageInfo> chats;
  final bool isLoading;

  int get totalBytes => chats.fold<int>(0, (sum, c) => sum + c.totalBytes);

  int bytesForCategory(StorageCategory category) =>
      chats.fold<int>(0, (sum, c) => sum + c.bytesFor(category));

  ChatStorageInfo? findChat(String chatId) {
    for (final info in chats) {
      if (info.chatId == chatId) {
        return info;
      }
    }
    return null;
  }

  StorageState copyWith({
    List<ChatStorageInfo>? chats,
    bool? isLoading,
  }) {
    return StorageState(
      chats: chats ?? this.chats,
      isLoading: isLoading ?? this.isLoading,
    );
  }
}

class StorageNotifier extends Notifier<StorageState> {
  @override
  StorageState build() {
    final chats = ref.watch(chatsProvider);
    final cleanup = ref.watch(chatCleanupProvider);
    final repo = ref.watch(repositoryProvider);

    if (chats.isEmpty) {
      return const StorageState();
    }

    if (repo == null || !repo.isSignedIn) {
      return StorageState(
        chats: chats.map((c) => _emptyForChat(c)).toList(),
      );
    }

    Future.microtask(() => _load(chats, cleanup));
    return StorageState(
      chats: chats.map(_emptyForChat).toList(),
      isLoading: true,
    );
  }

  static ChatStorageInfo _emptyForChat(Chat chat) {
    return ChatStorageInfo(
      chatId: chat.id,
      chatName: chat.name,
      photoPath: chat.photoPath,
      isGroup: chat.isGroup,
    );
  }

  Future<void> _load(List<Chat> chats, ChatCleanupState cleanup) async {
    final repo = ref.read(repositoryProvider);
    if (repo == null || !repo.isSignedIn) {
      return;
    }
    try {
      final results = await Future.wait(
        chats.map(
          (chat) => repo.fetchChatStorage(
            chat,
            clearedUpToSequence: cleanup.cutoffFor(chat.id),
            clearedCategories: cleanup.categoriesFor(chat.id),
            clearedItemIds: cleanup.itemsFor(chat.id),
          ),
        ),
      );
      results.sort((a, b) => b.totalBytes.compareTo(a.totalBytes));
      state = StorageState(chats: results, isLoading: false);
    } catch (_) {
      state = state.copyWith(isLoading: false);
    }
  }

  Future<void> refresh() async {
    await _load(ref.read(chatsProvider), ref.read(chatCleanupProvider));
  }

  /// Deletes selected data categories for a single chat without affecting others.
  Future<void> deleteCategories(
    String chatId,
    Set<StorageCategory> categories,
  ) async {
    if (categories.isEmpty) {
      return;
    }
    if (categories.contains(StorageCategory.messages)) {
      // Clearing messages also clears unread count and message preview for this chat.
      await ref.read(chatsProvider.notifier).clearChat(chatId);
    }
    await ref
        .read(chatCleanupProvider.notifier)
        .addClearedCategories(chatId, categories);

    state = state.copyWith(
      chats: [
        for (final info in state.chats)
          if (info.chatId == chatId)
            info.clearingCategories(categories)
          else
            info,
      ],
    );
    await refresh();
  }

  /// Deletes specific selected media items (photos / voice messages) for a chat.
  Future<void> deleteItems(
    String chatId,
    Set<String> itemIds,
  ) async {
    if (itemIds.isEmpty) {
      return;
    }
    await ref.read(chatCleanupProvider.notifier).addClearedItems(chatId, itemIds);
    state = state.copyWith(
      chats: [
        for (final info in state.chats)
          if (info.chatId == chatId)
            info.removingItemIds(itemIds)
          else
            info,
      ],
    );
    await refresh();
  }

  /// Clears all messages & media for a single chat without affecting others.
  Future<void> clearChat(String chatId) async {
    await ref.read(chatsProvider.notifier).clearChat(chatId);
    state = state.copyWith(
      chats: [
        for (final info in state.chats)
          if (info.chatId == chatId)
            ChatStorageInfo(
              chatId: info.chatId,
              chatName: info.chatName,
              photoPath: info.photoPath,
              isGroup: info.isGroup,
            )
          else
            info,
      ],
    );
    await refresh();
  }
}

final storageProvider =
    NotifierProvider<StorageNotifier, StorageState>(StorageNotifier.new);
