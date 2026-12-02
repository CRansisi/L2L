import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/constants/app_strings.dart';
import '../../providers/chats_provider.dart';
import '../../shared/widgets/empty_state.dart';

class StorageScreen extends ConsumerWidget {
  const StorageScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final chats = ref.watch(chatsProvider);
    return Scaffold(
      appBar: AppBar(title: const Text(AppStrings.storage)),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Text(AppStrings.totalUsed, style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          Text(AppStrings.usedAmount),
          const SizedBox(height: 8),
          const LinearProgressIndicator(value: 0),
          const SizedBox(height: 24),
          if (chats.isEmpty)
            const SizedBox(
              height: 260,
              child: EmptyState(
                message: AppStrings.noStorage,
                icon: Icons.storage_outlined,
              ),
            )
          else
            ...chats.map(
              (chat) => ListTile(
                title: Text(chat.name),
                trailing: TextButton(
                  onPressed: () {
                    ref.read(chatsProvider.notifier).clearChat(chat.id);
                  },
                  style: const ButtonStyle(
                    minimumSize: WidgetStatePropertyAll(Size(48, 48)),
                  ),
                  child: const Text(AppStrings.clear),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
