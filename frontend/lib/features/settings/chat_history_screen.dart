import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/constants/app_strings.dart';
import '../../providers/chats_provider.dart';
import '../../providers/settings_provider.dart';
import '../../shared/widgets/empty_state.dart';
import '../../shared/widgets/switch_tile.dart';

class ChatHistoryScreen extends ConsumerStatefulWidget {
  const ChatHistoryScreen({super.key});

  @override
  ConsumerState<ChatHistoryScreen> createState() => _ChatHistoryScreenState();
}

class _ChatHistoryScreenState extends ConsumerState<ChatHistoryScreen> {
  bool _confirmClear = false;

  void _clearChats() {
    if (!_confirmClear) {
      setState(() => _confirmClear = true);
      return;
    }
    ref.read(chatsProvider.notifier).clearAll();
    setState(() => _confirmClear = false);
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text(AppStrings.chatsCleared)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsProvider);
    final chats = ref.watch(chatsProvider);
    return Scaffold(
      appBar: AppBar(title: const Text(AppStrings.chatHistory)),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          SwitchTile(
            title: AppStrings.showOriginalByDefault,
            value: settings.showOriginalByDefault,
            onChanged: (value) => ref
                .read(settingsProvider.notifier)
                .update(settings.copyWith(showOriginalByDefault: value)),
          ),
          const SizedBox(height: 16),
          OutlinedButton(
            onPressed: _clearChats,
            style: const ButtonStyle(
              minimumSize: WidgetStatePropertyAll(Size.fromHeight(48)),
            ),
            child: Text(
              _confirmClear ? AppStrings.clearChatsConfirm : AppStrings.clearAllChats,
            ),
          ),
          if (chats.isEmpty)
            const SizedBox(
              height: 240,
              child: EmptyState(
                message: AppStrings.noChats,
                icon: Icons.history,
              ),
            ),
        ],
      ),
    );
  }
}
