import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../data/l2l_repository.dart';
import '../models/chat.dart';
import '../models/message.dart';
import 'backend_providers.dart';

class ChatsNotifier extends Notifier<List<Chat>> {
  Timer? _debounce;
  final Set<String> _hidden = {};
  List<Chat> _all = const [];

  @override
  List<Chat> build() {
    final userId = ref.watch(sessionUserIdProvider).valueOrNull;
    final repo = ref.watch(repositoryProvider);
    if (repo == null || userId == null) {
      return const [];
    }
    final channel = repo.subscribeInbox(_scheduleRefresh);
    ref.onDispose(() {
      _debounce?.cancel();
      repo.removeChannel(channel);
    });
    refresh();
    return const [];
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
      _all = await repo.listConversations();
      state = _all.where((chat) => !_hidden.contains(chat.id)).toList();
    } catch (_) {
      // Keep the last known list; realtime/reconnect will refresh again.
    }
  }

  /// Hides chats from this device's list only. Messages stay on the server.
  void clearAll() {
    _hidden.addAll(_all.map((chat) => chat.id));
    state = const [];
  }

  void clearChat(String chatId) {
    _hidden.add(chatId);
    state = state.where((chat) => chat.id != chatId).toList();
  }
}

final chatsProvider =
    NotifierProvider<ChatsNotifier, List<Chat>>(ChatsNotifier.new);

class MessagesNotifier extends FamilyNotifier<List<Message>, String> {
  Timer? _debounce;
  final Map<String, Message> _outbox = {};
  final Map<String, ({String text, String? replyTo})> _outboxPayload = {};
  List<Message> _server = const [];
  bool hasMore = true;
  int _markedRead = 0;
  bool _ensureRequested = false;

  @override
  List<Message> build(String arg) {
    final userId = ref.watch(sessionUserIdProvider).valueOrNull;
    final repo = ref.watch(repositoryProvider);
    if (repo == null || userId == null) {
      return const [];
    }
    final channel = repo.subscribeChat(arg, _scheduleReload);
    ref.onDispose(() {
      _debounce?.cancel();
      repo.removeChannel(channel);
    });
    Future.microtask(reload);
    return const [];
  }

  void _scheduleReload() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 250), reload);
  }

  void _publish() {
    final serverClientIds =
        _server.map((m) => m.clientMessageId).whereType<String>().toSet();
    _outbox.removeWhere((id, m) => serverClientIds.contains(id));
    state = [..._server, ..._outbox.values];
  }

  Future<void> reload() async {
    final repo = ref.read(repositoryProvider);
    if (repo == null || !repo.isSignedIn) {
      return;
    }
    try {
      final latest = await repo.fetchMessages(arg);
      // Keep any older pages already loaded.
      final loadedOlder = _server.where(
          (m) => latest.isEmpty || m.sequence < latest.first.sequence);
      _server = [...loadedOlder, ...latest];
      if (_server.length < L2LRepository.pageSize) {
        hasMore = false;
      }
      _publish();
      await _syncReceiptsAndTranslations(repo);
    } catch (_) {
      // Offline: state stays; the reconnect subscription reloads from the DB.
    }
  }

  Future<void> _syncReceiptsAndTranslations(L2LRepository repo) async {
    final incoming = _server.where((m) => !m.isOutgoing).toList();
    if (incoming.isNotEmpty) {
      final latestSequence = incoming.last.sequence;
      if (latestSequence > _markedRead) {
        _markedRead = latestSequence;
        await repo.markDelivered(arg);
        await repo.markRead(arg, latestSequence);
      }
    }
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
    final older =
        await repo.fetchMessages(arg, beforeSequence: _server.first.sequence);
    if (older.length < L2LRepository.pageSize) {
      hasMore = false;
    }
    _server = [...older, ..._server];
    _publish();
  }

  Future<void> send(String text, {String? replyToId, String? replyPreview}) async {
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
      sequence: 1 << 30,
    );
    _publish();
    await _deliver(clientId);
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
