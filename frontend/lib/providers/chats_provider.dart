import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/chat.dart';
import '../models/message.dart';

class ChatsNotifier extends Notifier<List<Chat>> {
  @override
  List<Chat> build() => const [];

  void clearAll() => state = const [];

  void clearChat(String chatId) {
    state = state.where((chat) => chat.id != chatId).toList();
  }
}

final chatsProvider =
    NotifierProvider<ChatsNotifier, List<Chat>>(ChatsNotifier.new);

final messagesProvider = Provider.family<List<Message>, String>(
  (ref, _) => const [],
);

final typingProvider = Provider.family<bool, String>((ref, _) => false);
