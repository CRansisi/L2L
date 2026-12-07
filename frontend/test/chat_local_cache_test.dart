import 'package:bhasha_bridge/core/utils/chat_local_cache.dart';
import 'package:bhasha_bridge/models/chat.dart';
import 'package:bhasha_bridge/models/message.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('ChatLocalCache persists chats and recent messages across app restarts', () async {
    SharedPreferences.setMockInitialValues({});

    final now = DateTime.utc(2026, 12, 7, 14, 30);
    final chats = [
      Chat(
        id: 'chat-1',
        name: 'Ransisi',
        lastMessage: 'Hello machan',
        lastMessageAt: now,
        unreadCount: 2,
        isPinned: true,
      ),
    ];
    await ChatLocalCache.saveChats('user-1', chats);
    final loadedChats = await ChatLocalCache.loadChats('user-1');
    expect(loadedChats, isNotNull);
    expect(loadedChats!.length, 1);
    expect(loadedChats.first.name, 'Ransisi');
    expect(loadedChats.first.lastMessage, 'Hello machan');
    expect(loadedChats.first.unreadCount, 2);
    expect(loadedChats.first.isPinned, isTrue);

    final messages = List.generate(
      50,
      (i) => Message(
        id: 'm-$i',
        text: 'Translated $i',
        originalText: 'Original $i',
        sourceLanguage: 'Singlish',
        isOutgoing: i.isEven,
        sequence: i + 1,
        createdAt: now.add(Duration(minutes: i)),
      ),
    );
    await ChatLocalCache.saveMessages('user-1', 'chat-1', messages);
    final loadedMsgs = await ChatLocalCache.loadMessages('user-1', 'chat-1');
    expect(loadedMsgs, isNotNull);
    expect(loadedMsgs!.length, ChatLocalCache.maxCachedMessagesPerChat);
    expect(loadedMsgs.first.id, 'm-10');
    expect(loadedMsgs.last.id, 'm-49');
    expect(loadedMsgs.last.originalText, 'Original 49');
    expect(loadedMsgs.last.sourceLanguage, 'Singlish');
  });
}
