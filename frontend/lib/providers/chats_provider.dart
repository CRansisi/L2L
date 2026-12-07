import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../core/utils/local_preferences.dart';
import '../core/utils/notification_feedback_service.dart';
import '../core/utils/system_notification_service.dart';
import '../data/l2l_repository.dart';
import '../models/chat.dart';
import '../models/chat_storage_info.dart';
import '../models/message.dart';
import 'backend_providers.dart';
import 'settings_provider.dart';

class ChatCleanupState {
  const ChatCleanupState({
    this.clearedCutoffs = const {},
    this.clearedCategories = const {},
    this.clearedItemIds = const {},
    this.hiddenMessageIds = const {},
  });

  final Map<String, int> clearedCutoffs;
  final Map<String, Set<StorageCategory>> clearedCategories;
  final Map<String, Set<String>> clearedItemIds;
  final Map<String, Set<String>> hiddenMessageIds;

  int cutoffFor(String chatId) => clearedCutoffs[chatId] ?? 0;

  Set<StorageCategory> categoriesFor(String chatId) =>
      clearedCategories[chatId] ?? const {};

  Set<String> itemsFor(String chatId) => clearedItemIds[chatId] ?? const {};

  Set<String> hiddenMessagesFor(String chatId) =>
      hiddenMessageIds[chatId] ?? const {};
}

class ChatCleanupNotifier extends Notifier<ChatCleanupState> {
  @override
  ChatCleanupState build() {
    Future.microtask(_load);
    return const ChatCleanupState();
  }

  Future<void> _load() async {
    final cutoffs = await LocalPreferences.loadClearedCutoffs();
    final categories = await LocalPreferences.loadClearedCategories();
    final items = await LocalPreferences.loadClearedItemIds();
    final hiddenMsgs = await LocalPreferences.loadHiddenMessageIds();
    state = ChatCleanupState(
      clearedCutoffs: cutoffs,
      clearedCategories: categories,
      clearedItemIds: items,
      hiddenMessageIds: hiddenMsgs,
    );
  }

  Future<void> setChatCutoff(String chatId, int upToSequence) async {
    final nextCutoffs = Map<String, int>.from(state.clearedCutoffs);
    final current = nextCutoffs[chatId] ?? 0;
    nextCutoffs[chatId] = upToSequence > current ? upToSequence : current;
    final nextCats = Map<String, Set<StorageCategory>>.from(
      state.clearedCategories,
    )..remove(chatId);
    final nextItems = Map<String, Set<String>>.from(
      state.clearedItemIds,
    )..remove(chatId);
    final nextHidden = Map<String, Set<String>>.from(
      state.hiddenMessageIds,
    )..remove(chatId);
    state = ChatCleanupState(
      clearedCutoffs: nextCutoffs,
      clearedCategories: nextCats,
      clearedItemIds: nextItems,
      hiddenMessageIds: nextHidden,
    );
    await LocalPreferences.saveClearedCutoffs(nextCutoffs);
    await LocalPreferences.saveClearedCategories(nextCats);
    await LocalPreferences.saveClearedItemIds(nextItems);
    await LocalPreferences.saveHiddenMessageIds(nextHidden);
  }

  Future<void> addClearedCategories(
    String chatId,
    Set<StorageCategory> categories,
  ) async {
    if (categories.isEmpty) {
      return;
    }
    final nextCats = Map<String, Set<StorageCategory>>.from(
      state.clearedCategories,
    );
    nextCats[chatId] = {...(nextCats[chatId] ?? const {}), ...categories};
    state = ChatCleanupState(
      clearedCutoffs: state.clearedCutoffs,
      clearedCategories: nextCats,
      clearedItemIds: state.clearedItemIds,
      hiddenMessageIds: state.hiddenMessageIds,
    );
    await LocalPreferences.saveClearedCategories(nextCats);
  }

  Future<void> addClearedItems(
    String chatId,
    Set<String> itemIds,
  ) async {
    if (itemIds.isEmpty) {
      return;
    }
    final nextItems = Map<String, Set<String>>.from(state.clearedItemIds);
    nextItems[chatId] = {...(nextItems[chatId] ?? const {}), ...itemIds};
    state = ChatCleanupState(
      clearedCutoffs: state.clearedCutoffs,
      clearedCategories: state.clearedCategories,
      clearedItemIds: nextItems,
      hiddenMessageIds: state.hiddenMessageIds,
    );
    await LocalPreferences.saveClearedItemIds(nextItems);
  }

  Future<void> hideMessageForMe(
    String chatId, {
    String? messageId,
    String? attachmentId,
  }) async {
    final nextHidden = Map<String, Set<String>>.from(state.hiddenMessageIds);
    if (messageId != null && messageId.isNotEmpty) {
      nextHidden[chatId] = {...(nextHidden[chatId] ?? const {}), messageId};
    }
    final nextItems = Map<String, Set<String>>.from(state.clearedItemIds);
    if (attachmentId != null && attachmentId.isNotEmpty) {
      nextItems[chatId] = {...(nextItems[chatId] ?? const {}), attachmentId};
    }
    state = ChatCleanupState(
      clearedCutoffs: state.clearedCutoffs,
      clearedCategories: state.clearedCategories,
      clearedItemIds: nextItems,
      hiddenMessageIds: nextHidden,
    );
    await LocalPreferences.saveHiddenMessageIds(nextHidden);
    await LocalPreferences.saveClearedItemIds(nextItems);
  }
}

final chatCleanupProvider =
    NotifierProvider<ChatCleanupNotifier, ChatCleanupState>(
  ChatCleanupNotifier.new,
);

class ChatsNotifier extends Notifier<List<Chat>> {
  static final Map<String, List<Chat>> _memoryCacheByUser = {};
  Timer? _debounce;
  final Set<String> _clearedIds = {};
  List<Chat> _all = const [];
  bool _initialLoaded = false;
  bool _isLoading = false;
  final Map<String, int> _lastUnread = {};

  bool get isLoading => _isLoading;

  @override
  List<Chat> build() {
    final userId = ref.watch(sessionUserIdProvider).valueOrNull;
    final repo = ref.watch(repositoryProvider);
    if (repo == null || userId == null) {
      _isLoading = false;
      return const [];
    }
    final cached = _memoryCacheByUser[userId];
    if (cached != null) {
      _all = cached;
      _isLoading = false;
    } else {
      _isLoading = true;
    }
    final channel = repo.subscribeInbox(_scheduleRefresh);
    ref.onDispose(() {
      _debounce?.cancel();
      repo.removeChannel(channel);
    });
    Future.microtask(refresh);
    return cached ?? const [];
  }

  void _scheduleRefresh() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 300), refresh);
  }

  Future<void> refresh() async {
    final repo = ref.read(repositoryProvider);
    if (repo == null || !repo.isSignedIn) {
      return;
    }
    try {
      final fetched = await repo.listConversations();
      final cleanup = ref.read(chatCleanupProvider);
      final next = fetched.map((chat) {
        final cleared = _clearedIds.contains(chat.id) ||
            cleanup.categoriesFor(chat.id).contains(StorageCategory.messages);
        if (cleared) {
          return chat.copyWith(clearLastMessage: true, unreadCount: 0);
        }
        return chat;
      }).toList();

      if (_initialLoaded) {
        final incomingChats = next
            .where((chat) => chat.unreadCount > (_lastUnread[chat.id] ?? 0))
            .toList();
        if (incomingChats.isNotEmpty) {
          final settings = ref.read(settingsProvider);
          unawaited(
            NotificationFeedbackService.instance
                .playIncomingMessageAlert(settings),
          );
          for (final chat in incomingChats) {
            if (SystemNotificationService.instance.activeChatId == chat.id) {
              continue;
            }
            unawaited(
              SystemNotificationService.instance.showMessageNotification(
                chatId: chat.id,
                title: chat.name,
                body: chat.lastMessage ?? 'New message',
                settings: settings,
              ),
            );
          }
        }
      }
      _initialLoaded = true;
      for (final chat in next) {
        _lastUnread[chat.id] = chat.unreadCount;
      }
      _all = next;
      final uid = repo.userId;
      if (uid != null) {
        _memoryCacheByUser[uid] = next;
      }
      _isLoading = false;
      state = List<Chat>.of(_all);
    } catch (_) {
      // Keep the last known list; realtime/reconnect will refresh again.
      if (_isLoading) {
        _isLoading = false;
        state = List<Chat>.of(_all);
      }
    }
  }

  /// Immediately updates unread count to 0 when a chat is opened so category
  /// chips update without waiting for a round-trip.
  void markChatReadLocally(String chatId) {
    final source = _all.isNotEmpty ? _all : state;
    _all = [
      for (final chat in source)
        if (chat.id == chatId) chat.copyWith(unreadCount: 0) else chat,
    ];
    state = _all;
  }

  /// Immediately updates favourite status in memory so Favourites count updates
  /// without waiting for a network refresh.
  void setFavouriteLocally(String chatId, bool isFavourite) {
    final source = _all.isNotEmpty ? _all : state;
    _all = [
      for (final chat in source)
        if (chat.id == chatId) chat.copyWith(isFavourite: isFavourite) else chat,
    ];
    state = _all;
  }

  /// Immediately updates a conversation's avatar photo in memory.
  void setChatAvatarLocally(String chatId, String? photoPath) {
    final source = _all.isNotEmpty ? _all : state;
    final clear = photoPath == null || photoPath.trim().isEmpty;
    _all = [
      for (final chat in source)
        if (chat.id == chatId)
          chat.copyWith(photoPath: photoPath, clearPhotoPath: clear)
        else
          chat,
    ];
    state = _all;
  }

  /// Clears messages in a single chat on this device without affecting others.
  Future<void> clearChat(String chatId) async {
    _clearedIds.add(chatId);
    final repo = ref.read(repositoryProvider);
    var cutoff = ref.read(chatCleanupProvider).cutoffFor(chatId);
    if (repo != null && repo.isSignedIn) {
      try {
        final latestSeq = await repo.latestMessageSequence(chatId);
        if (latestSeq > cutoff) {
          cutoff = latestSeq;
        }
        if (cutoff > 0) {
          await repo.markRead(chatId, cutoff);
        }
      } catch (_) {}
    }
    await ref.read(chatCleanupProvider.notifier).setChatCutoff(
          chatId,
          cutoff > 0 ? cutoff : (1 << 20),
        );
    _all = [
      for (final chat in _all)
        if (chat.id == chatId)
          chat.copyWith(clearLastMessage: true, unreadCount: 0)
        else
          chat,
    ];
    state = _all;
    ref.invalidate(messagesProvider(chatId));
  }

  /// Clears message history across all chats on this device and resets unread counts.
  Future<void> clearAll() async {
    final ids = _all.map((chat) => chat.id).toList();
    for (final id in ids) {
      await clearChat(id);
    }
  }

  /// Persists per-user chat clearing on the backend without deleting messages
  /// for any other participant, falling back to local cutoff if needed.
  Future<void> clearChatHistory(String chatId) async {
    final repo = ref.read(repositoryProvider);
    if (repo == null || !repo.isSignedIn) {
      await clearChat(chatId);
      return;
    }
    try {
      await repo.clearConversationHistory(chatId);

      _all = [
        for (final chat in _all)
          if (chat.id == chatId)
            chat.copyWith(clearLastMessage: true, unreadCount: 0)
          else
            chat,
      ];
      state = _all;

      ref.read(messagesProvider(chatId).notifier).clearLocalMessages();
      ref.invalidate(messagesProvider(chatId));
      await refresh();
    } catch (error) {
      final msg = error.toString().toLowerCase();
      if (msg.contains('pgrst202') ||
          msg.contains('42883') ||
          msg.contains('clear_conversation_history')) {
        await clearChat(chatId);
      } else {
        rethrow;
      }
    }
  }
}

final chatsProvider =
    NotifierProvider<ChatsNotifier, List<Chat>>(ChatsNotifier.new);

final groupMembersProvider =
    FutureProvider.family<List<GroupMember>, String>((ref, chatId) async {
  final userId = ref.watch(sessionUserIdProvider).valueOrNull;
  final repo = ref.watch(repositoryProvider);
  if (repo == null || userId == null || !repo.isSignedIn) {
    return const [];
  }
  try {
    return await repo.groupMembers(chatId);
  } catch (_) {
    return const [];
  }
});

class MessagesNotifier extends FamilyNotifier<List<Message>, String> {
  static final Map<String, List<Message>> _memoryCache = {};
  Timer? _debounce;
  final Map<String, Message> _outbox = {};
  final Map<String, ({String text, String? replyTo})> _outboxPayload = {};
  List<Message> _server = const [];
  bool hasMore = true;
  int _markedRead = 0;
  bool _ensureRequested = false;
  bool _initialLoadDone = false;
  bool _isLoading = false;
  String? _cacheKey;

  bool get isLoading => _isLoading;

  @override
  List<Message> build(String arg) {
    _debounce?.cancel();
    _server = const [];
    _outbox.clear();
    _outboxPayload.clear();
    hasMore = true;
    _markedRead = 0;
    _ensureRequested = false;
    _initialLoadDone = false;
    _cacheKey = null;

    final userId = ref.watch(sessionUserIdProvider).valueOrNull;
    final repo = ref.watch(repositoryProvider);
    ref.watch(chatCleanupProvider);
    if (repo == null || userId == null) {
      _isLoading = false;
      return const [];
    }
    _cacheKey = '$userId:$arg';
    final cached = _memoryCache[_cacheKey!];
    if (cached != null) {
      _server = cached;
      _isLoading = false;
    } else {
      _isLoading = true;
    }
    final channel = repo.subscribeChat(
      arg,
      _scheduleReload,
      onMembershipChange: () {
        ref.read(chatMembershipTickProvider(arg).notifier).state++;
      },
    );
    ref.onDispose(() {
      _debounce?.cancel();
      repo.removeChannel(channel);
    });
    Future.microtask(reload);
    if (cached != null) {
      return _visibleList();
    }
    return const [];
  }

  void clearLocalMessages() {
    _debounce?.cancel();
    _server = const [];
    _outbox.clear();
    _outboxPayload.clear();
    if (_cacheKey != null) {
      _memoryCache.remove(_cacheKey);
    }
    hasMore = false;
    _markedRead = 0;
    _isLoading = false;
    state = const [];
  }

  void _scheduleReload() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 250), reload);
  }

  List<Message> _visibleList() {
    final cleanup = ref.read(chatCleanupProvider);
    final cutoff = cleanup.cutoffFor(arg);
    final hideMessages =
        cleanup.categoriesFor(arg).contains(StorageCategory.messages);
    final hiddenIds = cleanup.hiddenMessagesFor(arg);

    final visibleServer = hideMessages
        ? const <Message>[]
        : _server
            .where(
              (m) =>
                  (m.sequence > cutoff || (cutoff == 0 && m.isSystemEvent)) &&
                  !hiddenIds.contains(m.id),
            )
            .toList();

    final serverClientIds = visibleServer
        .map((m) => m.clientMessageId)
        .whereType<String>()
        .toSet();
    _outbox.removeWhere((id, m) => serverClientIds.contains(id));
    return [
      ...visibleServer,
      ..._outbox.values.where((m) => !hiddenIds.contains(m.id)),
    ];
  }

  void _publish() {
    state = _visibleList();
  }

  List<Message> _mergeTimeline(List<Message> a, List<Message> b) {
    final byKey = <(bool, String), Message>{};
    for (final item in a) {
      byKey[(item.isSystemEvent, item.id)] = item;
    }
    for (final item in b) {
      byKey[(item.isSystemEvent, item.id)] = item;
    }
    final merged = byKey.values.toList()..sort(L2LRepository.compareTimelineItems);
    return merged;
  }

  Future<void> reload() async {
    final repo = ref.read(repositoryProvider);
    if (repo == null || !repo.isSignedIn) {
      return;
    }
    try {
      final latest = await repo.fetchMessages(arg);
      if (latest.isEmpty) {
        _server = const [];
        hasMore = false;
      } else {
        final normalLatest = latest.where((m) => !m.isSystemEvent).toList();
        final firstLatestSeq = latest.first.sequence;
        // Keep any older pages already loaded.
        final loadedOlder =
            _server.where((m) => m.sequence < firstLatestSeq).toList();
        _server = _mergeTimeline(loadedOlder, latest);
        if (normalLatest.length < L2LRepository.pageSize &&
            latest.length < L2LRepository.pageSize) {
          hasMore = false;
        }
      }
      if (_cacheKey != null) {
        _memoryCache[_cacheKey!] = _server;
      }
      _isLoading = false;
      _publish();
      await _syncReceiptsAndTranslations(repo);
    } catch (_) {
      // Offline: state stays; the reconnect subscription reloads from the DB.
      if (_isLoading) {
        _isLoading = false;
        _publish();
      }
    }
  }

  Future<void> _syncReceiptsAndTranslations(L2LRepository repo) async {
    final incoming =
        _server.where((m) => !m.isOutgoing && !m.isSystemEvent).toList();
    if (incoming.isNotEmpty) {
      final latestSequence = incoming.last.sequence;
      if (latestSequence > _markedRead) {
        final shouldPlayTone = _initialLoadDone && _markedRead > 0;
        _markedRead = latestSequence;
        if (shouldPlayTone) {
          final settings = ref.read(settingsProvider);
          if (settings.conversationTones) {
            unawaited(
              NotificationFeedbackService.instance
                  .playConversationTone(settings),
            );
            if (settings.messageNotifications) {
              unawaited(
                NotificationFeedbackService.instance
                    .triggerVibration(settings.vibrateMode),
              );
              NotificationFeedbackService.instance
                  .triggerLedBlink(settings.notificationLight);
            }
          } else {
            unawaited(
              NotificationFeedbackService.instance
                  .playIncomingMessageAlert(settings),
            );
          }
        }
        ref.read(chatsProvider.notifier).markChatReadLocally(arg);
        unawaited(SystemNotificationService.instance.clearChatNotification(arg));
        await repo.markDelivered(arg);
        await repo.markRead(arg, latestSequence);
        unawaited(ref.read(chatsProvider.notifier).refresh());
      }
    } else {
      ref.read(chatsProvider.notifier).markChatReadLocally(arg);
    }
    _initialLoadDone = true;
    if (incoming.any((m) => m.isPending)) {
      if (!_ensureRequested) {
        _ensureRequested = true;
        await repo.ensureTranslations(arg); // e.g. after a language change
      }
      unawaited(repo.kickTranslations());
    }
  }

  Future<void> loadOlder() async {
    final repo = ref.read(repositoryProvider);
    if (repo == null || _server.isEmpty || !hasMore) {
      return;
    }
    final normal = _server.where((m) => !m.isSystemEvent).toList();
    if (normal.isEmpty) {
      hasMore = false;
      return;
    }
    final older =
        await repo.fetchMessages(arg, beforeSequence: normal.first.sequence);
    final olderNormalCount = older.where((m) => !m.isSystemEvent).length;
    if (olderNormalCount < L2LRepository.pageSize) {
      hasMore = false;
    }
    _server = _mergeTimeline(older, _server);
    _publish();
  }

  Future<void> send(
    String text, {
    String? replyToId,
    String? replyPreview,
    String? replyToSenderName,
  }) async {
    final repo = ref.read(repositoryProvider);
    if (repo == null) {
      return;
    }
    final clientId = _uuid();
    _outboxPayload[clientId] = (text: text, replyTo: replyToId);
    _outbox[clientId] = Message(
      id: clientId,
      text: text,
      isOutgoing: true,
      originalText: text,
      status: DeliveryStatus.sending,
      createdAt: DateTime.now(),
      replyToId: replyToId,
      replyPreview: replyPreview,
      replyToSenderName: replyToSenderName,
      sequence: 1 << 30,
    );
    _publish();
    await _deliver(clientId);
  }

  Future<void> sendImage({
    required Uint8List bytes,
    required String fileName,
    required String mimeType,
    String caption = '',
    String? replyToId,
    String? replyPreview,
  }) => _sendAttachment(
    bytes: bytes,
    fileName: fileName,
    mimeType: mimeType,
    fallbackText: '📷 Photo',
    caption: caption,
    replyToId: replyToId,
    replyPreview: replyPreview,
    upload: (repo, clientId) => repo.sendImageAttachment(
      conversationId: arg,
      clientMessageId: clientId,
      bytes: bytes,
      fileName: fileName,
      mimeType: mimeType,
      caption: caption,
      replyToId: replyToId,
    ),
  );

  /// Sends a document attachment optimistically and uploads via repository.
  Future<void> sendDocument({
    required Uint8List bytes,
    required String fileName,
    required String mimeType,
    String caption = '',
    String? replyToId,
    String? replyPreview,
  }) => _sendAttachment(
    bytes: bytes,
    fileName: fileName,
    mimeType: mimeType,
    fallbackText:
        fileName.trim().isNotEmpty ? '📄 ${fileName.trim()}' : '📄 Document',
    caption: caption,
    replyToId: replyToId,
    replyPreview: replyPreview,
    upload: (repo, clientId) => repo.sendDocumentAttachment(
      conversationId: arg,
      clientMessageId: clientId,
      bytes: bytes,
      fileName: fileName,
      mimeType: mimeType,
      caption: caption,
      replyToId: replyToId,
    ),
  );

  Future<void> _sendAttachment({
    required Uint8List bytes,
    required String fileName,
    required String mimeType,
    required String fallbackText,
    required Future<void> Function(L2LRepository repo, String clientId) upload,
    String caption = '',
    String? replyToId,
    String? replyPreview,
  }) async {
    final repo = ref.read(repositoryProvider);
    if (repo == null) {
      return;
    }
    final clientId = _uuid();
    final previewUri = 'data:$mimeType;base64,${base64Encode(bytes)}';
    final displayText = caption.trim().isNotEmpty ? caption.trim() : fallbackText;
    _outbox[clientId] = Message(
      id: clientId,
      text: displayText,
      isOutgoing: true,
      originalText: displayText,
      status: DeliveryStatus.sending,
      createdAt: DateTime.now(),
      replyToId: replyToId,
      replyPreview: replyPreview,
      sequence: 1 << 30,
      attachmentUrl: previewUri,
      attachmentMimeType: mimeType,
      attachmentFileName: fileName,
    );
    _publish();
    try {
      await upload(repo, clientId);
      await reload();
    } catch (_) {
      final msg = _outbox[clientId];
      if (msg != null) {
        _outbox[clientId] = msg.copyWith(status: DeliveryStatus.failed);
        _publish();
      }
    }
  }

  /// Retries a failed send with the SAME client id, so it can never duplicate.
  Future<void> retrySend(String clientId) async {
    final message = _outbox[clientId];
    if (message == null) {
      return;
    }
    _outbox[clientId] = message.copyWith(status: DeliveryStatus.sending);
    _publish();
    await _deliver(clientId);
  }

  Future<void> _deliver(String clientId) async {
    final repo = ref.read(repositoryProvider);
    final payload = _outboxPayload[clientId];
    if (repo == null || payload == null) {
      return;
    }
    try {
      await repo.sendMessage(
        conversationId: arg,
        clientMessageId: clientId,
        text: payload.text,
        replyToId: payload.replyTo,
      );
      _outboxPayload.remove(clientId);
      await reload();
    } catch (_) {
      final message = _outbox[clientId];
      if (message != null) {
        _outbox[clientId] = message.copyWith(status: DeliveryStatus.failed);
        _publish();
      }
    }
  }

  static String _uuid() => const Uuid().v4();
}

final messagesProvider =
    NotifierProvider.family<MessagesNotifier, List<Message>, String>(
  MessagesNotifier.new,
);

final typingProvider = Provider.family<bool, String>((ref, _) => false);

final chatMembershipTickProvider =
    StateProvider.family<int, String>((ref, _) => 0);

final chatLanguageProvider =
    FutureProvider.family<String?, String>((ref, chatId) async {
  ref.watch(chatMembershipTickProvider(chatId));
  final userId = ref.watch(sessionUserIdProvider).valueOrNull;
  final repo = ref.watch(repositoryProvider);
  if (repo == null || userId == null || !repo.isSignedIn) {
    return null;
  }
  try {
    return await repo.getConversationLanguage(chatId);
  } catch (_) {
    return null;
  }
});
