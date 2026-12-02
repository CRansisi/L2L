import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/constants/app_strings.dart';
import '../../models/message.dart';
import '../../providers/chats_provider.dart';
import '../../providers/contacts_provider.dart';
import '../../providers/profile_provider.dart';
import '../../providers/settings_provider.dart';
import '../../shared/widgets/empty_state.dart';
import 'chat_app_bar.dart';
import 'message_bubble.dart';
import 'message_composer.dart';
import 'typing_indicator.dart';

class ChatScreen extends ConsumerStatefulWidget {
  const ChatScreen({required this.chatId, super.key});

  final String chatId;

  @override
  ConsumerState<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends ConsumerState<ChatScreen> {
  bool _isFavourite = false;
  final List<Message> _localMessages = [];

  void _sendMessage(String text) {
    setState(() {
      _localMessages.add(
        Message(
          id: DateTime.now().microsecondsSinceEpoch.toString(),
          text: text,
          isOutgoing: true,
        ),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final chats = ref.watch(chatsProvider);
    final contacts = ref.watch(contactsProvider);
    final matchingChats = chats.where((item) => item.id == widget.chatId);
    final matchingContacts =
        contacts.where((item) => item.id == widget.chatId);
    final chat = matchingChats.isEmpty ? null : matchingChats.first;
    final contact =
        matchingContacts.isEmpty ? null : matchingContacts.first;
    final profile = ref.watch(profileProvider);
    final messages = [
      ...ref.watch(messagesProvider(widget.chatId)),
      ..._localMessages,
    ];
    final settings = ref.watch(settingsProvider);
    final isTyping = ref.watch(typingProvider(widget.chatId));
    final name = chat?.name ?? contact?.name ?? '';
    final photoPath = chat?.photoPath ?? contact?.photoPath;
    final language =
        profile?.preferredLanguage?.nativeName ?? AppStrings.languageLabel;
    return Scaffold(
      appBar: ChatAppBar(
        name: name,
        photoPath: photoPath,
        isFavourite: _isFavourite,
        onFavouriteChanged: (value) => setState(() => _isFavourite = value),
      ),
      body: Column(
        children: [
          Expanded(
            child: messages.isEmpty && !isTyping
                ? const EmptyState(
                    message: AppStrings.noMessages,
                    icon: Icons.chat_bubble_outline,
                  )
                : ListView.builder(
                    padding: const EdgeInsets.all(12),
                    itemCount: messages.length + (isTyping ? 1 : 0),
                    itemBuilder: (context, index) {
                      if (isTyping && index == messages.length) {
                        return const TypingIndicator();
                      }
                      final message = messages[index];
                      return MessageBubble(
                        message: message,
                        isGroup: chat?.isGroup ?? false,
                        showOriginalByDefault: settings.showOriginalByDefault,
                      );
                    },
                  ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            child: Text(
              AppStrings.messagesShownIn.replaceFirst('{language}', language),
              style: Theme.of(context).textTheme.labelSmall,
              textAlign: TextAlign.center,
            ),
          ),
          MessageComposer(onSend: _sendMessage),
        ],
      ),
    );
  }
}
