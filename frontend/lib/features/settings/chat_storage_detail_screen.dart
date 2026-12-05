import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/constants/app_strings.dart';
import '../../core/theme/app_colors.dart';
import '../../models/chat_storage_info.dart';
import '../../providers/chats_provider.dart';
import '../../providers/storage_provider.dart';
import '../../shared/widgets/app_avatar.dart';
import 'storage_screen.dart';

class ChatStorageDetailScreen extends ConsumerStatefulWidget {
  const ChatStorageDetailScreen({required this.chatId, super.key});

  final String chatId;

  @override
  ConsumerState<ChatStorageDetailScreen> createState() =>
      _ChatStorageDetailScreenState();
}

class _ChatStorageDetailScreenState
    extends ConsumerState<ChatStorageDetailScreen> {
  final Set<StorageCategory> _selected = {};
  bool _busy = false;

  IconData _iconFor(StorageCategory category) {
    switch (category) {
      case StorageCategory.messages:
        return Icons.chat_bubble_outline;
      case StorageCategory.images:
        return Icons.image_outlined;
      case StorageCategory.videos:
        return Icons.videocam_outlined;
      case StorageCategory.documents:
        return Icons.insert_drive_file_outlined;
      case StorageCategory.voice:
        return Icons.mic_none_outlined;
    }
  }

  Color _colorFor(StorageCategory category) {
    switch (category) {
      case StorageCategory.messages:
        return AppColors.primary;
      case StorageCategory.images:
        return AppColors.accent;
      case StorageCategory.videos:
        return AppColors.primaryDeep;
      case StorageCategory.documents:
        return const Color(0xFF4C8C99);
      case StorageCategory.voice:
        return const Color(0xFF7CB7C2);
    }
  }

  Future<void> _deleteSelected() async {
    if (_selected.isEmpty || _busy) {
      return;
    }
    final confirmed = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text(AppStrings.deleteSelectedTitle),
            content: const Text(AppStrings.deleteSelectedWarning),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text(AppStrings.cancel),
              ),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.error,
                  foregroundColor: Colors.white,
                  minimumSize: const Size(88, 42),
                ),
                onPressed: () => Navigator.pop(context, true),
                child: const Text(AppStrings.deleteSelected),
              ),
            ],
          ),
        ) ??
        false;
    if (!confirmed) {
      return;
    }
    setState(() => _busy = true);
    await ref
        .read(storageProvider.notifier)
        .deleteCategories(widget.chatId, Set<StorageCategory>.from(_selected));
    if (mounted) {
      setState(() {
        _selected.clear();
        _busy = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text(AppStrings.selectedDataDeleted)),
      );
    }
  }

  Future<void> _clearAllMessages() async {
    if (_busy) {
      return;
    }
    final confirmed = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text(AppStrings.clearChatConfirmTitle),
            content: const Text(AppStrings.clearChatWarning),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text(AppStrings.cancel),
              ),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.error,
                  foregroundColor: Colors.white,
                  minimumSize: const Size(88, 42),
                ),
                onPressed: () => Navigator.pop(context, true),
                child: const Text(AppStrings.clearAllMessages),
              ),
            ],
          ),
        ) ??
        false;
    if (!confirmed) {
      return;
    }
    setState(() => _busy = true);
    await ref.read(storageProvider.notifier).clearChat(widget.chatId);
    if (mounted) {
      setState(() {
        _selected.clear();
        _busy = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text(AppStrings.chatCleared)),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final storage = ref.watch(storageProvider);
    final chats = ref.watch(chatsProvider);
    final chatFallback =
        chats.where((c) => c.id == widget.chatId).firstOrNull;
    final info = storage.findChat(widget.chatId) ??
        ChatStorageInfo(
          chatId: widget.chatId,
          chatName: chatFallback?.name ?? '',
          photoPath: chatFallback?.photoPath,
          isGroup: chatFallback?.isGroup ?? false,
        );

    return Scaffold(
      backgroundColor: AppColors.mainSurface,
      appBar: AppBar(title: Text(info.chatName.isEmpty ? AppStrings.manageStorage : info.chatName)),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: AppColors.secondarySurface,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: AppColors.border),
            ),
            child: Column(
              children: [
                Row(
                  children: [
                    AppAvatar(
                      name: info.chatName,
                      photoPath: info.photoPath,
                      radius: 28,
                      isGroup: info.isGroup,
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            info.chatName,
                            style: Theme.of(context)
                                .textTheme
                                .titleLarge
                                ?.copyWith(
                                  color: AppColors.textPrimary,
                                  fontWeight: FontWeight.w700,
                                ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '${AppStrings.usedSpace}: ${ChatStorageInfo.formatBytes(info.totalBytes)}',
                            style: Theme.of(context)
                                .textTheme
                                .bodyMedium
                                ?.copyWith(
                                  color: AppColors.primaryDeep,
                                  fontWeight: FontWeight.w600,
                                ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                StorageUsageBar(
                  segments: [
                    for (final cat in StorageCategory.values)
                      StorageBarSegment(
                        color: _colorFor(cat),
                        bytes: info.bytesFor(cat),
                      ),
                  ],
                  totalBytes: info.totalBytes,
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          Material(
            color: AppColors.mainSurface,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: const BorderSide(color: AppColors.border),
            ),
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                for (var i = 0; i < StorageCategory.values.length; i++) ...[
                  if (i > 0) const Divider(indent: 56),
                  _CategoryRow(
                    category: StorageCategory.values[i],
                    icon: _iconFor(StorageCategory.values[i]),
                    color: _colorFor(StorageCategory.values[i]),
                    count: info.countFor(StorageCategory.values[i]),
                    bytes: info.bytesFor(StorageCategory.values[i]),
                    selected: _selected.contains(StorageCategory.values[i]),
                    onChanged: info.bytesFor(StorageCategory.values[i]) == 0
                        ? null
                        : (checked) {
                            setState(() {
                              if (checked ?? false) {
                                _selected.add(StorageCategory.values[i]);
                              } else {
                                _selected.remove(StorageCategory.values[i]);
                              }
                            });
                          },
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed:
                      _selected.isEmpty || _busy ? null : _deleteSelected,
                  icon: const Icon(Icons.delete_outline),
                  label: const Text(AppStrings.deleteSelected),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.error,
                    side: BorderSide(
                      color: _selected.isEmpty
                          ? AppColors.border
                          : AppColors.error,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: FilledButton.icon(
                  onPressed: info.totalBytes == 0 || _busy
                      ? null
                      : _clearAllMessages,
                  icon: const Icon(Icons.delete_sweep_outlined),
                  label: const Text(AppStrings.clearAllMessages),
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.error,
                    foregroundColor: Colors.white,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),
        ],
      ),
    );
  }
}

class _CategoryRow extends StatelessWidget {
  const _CategoryRow({
    required this.category,
    required this.icon,
    required this.color,
    required this.count,
    required this.bytes,
    required this.selected,
    required this.onChanged,
  });

  final StorageCategory category;
  final IconData icon;
  final Color color;
  final int count;
  final int bytes;
  final bool selected;
  final ValueChanged<bool?>? onChanged;

  @override
  Widget build(BuildContext context) {
    return CheckboxListTile(
      value: selected,
      onChanged: onChanged,
      controlAffinity: ListTileControlAffinity.leading,
      secondary: Text(
        ChatStorageInfo.formatBytes(bytes),
        style: Theme.of(context).textTheme.labelLarge?.copyWith(
              color: bytes > 0 ? AppColors.primaryDeep : AppColors.textSecondary,
              fontWeight: FontWeight.w600,
            ),
      ),
      title: Row(
        children: [
          Icon(icon, size: 20, color: color),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              category.label,
              style: Theme.of(context).textTheme.titleSmall?.copyWith(
                    color: AppColors.textPrimary,
                  ),
            ),
          ),
        ],
      ),
      subtitle: Text(
        '$count ${count == 1 ? 'item' : 'items'}',
        style: Theme.of(context).textTheme.bodySmall,
      ),
    );
  }
}
