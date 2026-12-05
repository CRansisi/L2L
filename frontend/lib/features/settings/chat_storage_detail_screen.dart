import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/constants/app_strings.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/file_download_service.dart';
import '../../models/chat_storage_info.dart';
import '../../providers/chats_provider.dart';
import '../../providers/storage_provider.dart';
import '../../shared/widgets/app_avatar.dart';
import '../../shared/widgets/empty_state.dart';
import '../../shared/widgets/highlight_tab_bar.dart';
import 'storage_screen.dart';

enum _StorageMediaFilter { photos, voice }

enum _StorageSortOrder { newest, oldest, largest }

class ChatStorageDetailScreen extends ConsumerStatefulWidget {
  const ChatStorageDetailScreen({required this.chatId, super.key});

  final String chatId;

  @override
  ConsumerState<ChatStorageDetailScreen> createState() =>
      _ChatStorageDetailScreenState();
}

class _ChatStorageDetailScreenState
    extends ConsumerState<ChatStorageDetailScreen> {
  _StorageMediaFilter _selectedFilter = _StorageMediaFilter.photos;
  _StorageSortOrder _sortOrder = _StorageSortOrder.newest;
  final Set<String> _selectedIds = {};
  bool _busy = false;

  List<ChatStorageItem> _sortedItems(ChatStorageInfo info) {
    final raw = _selectedFilter == _StorageMediaFilter.photos
        ? info.imageItems
        : info.voiceItems;
    final list = List<ChatStorageItem>.from(raw);
    switch (_sortOrder) {
      case _StorageSortOrder.newest:
        list.sort((a, b) {
          final da = a.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
          final db = b.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
          return db.compareTo(da);
        });
      case _StorageSortOrder.oldest:
        list.sort((a, b) {
          final da = a.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
          final db = b.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
          return da.compareTo(db);
        });
      case _StorageSortOrder.largest:
        list.sort((a, b) => b.bytes.compareTo(a.bytes));
    }
    return list;
  }

  void _toggleItem(String id) {
    setState(() {
      if (_selectedIds.contains(id)) {
        _selectedIds.remove(id);
      } else {
        _selectedIds.add(id);
      }
    });
  }

  Future<void> _deleteSelected() async {
    if (_selectedIds.isEmpty || _busy) {
      return;
    }
    final confirmed = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text(AppStrings.deleteSelectedItemsTitle),
            content: const Text(AppStrings.deleteSelectedItemsWarning),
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
                child: const Text(AppStrings.delete),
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
        .deleteItems(widget.chatId, Set<String>.from(_selectedIds));
    if (mounted) {
      setState(() {
        _selectedIds.clear();
        _busy = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text(AppStrings.selectedDataDeleted)),
      );
    }
  }

  Future<void> _downloadSelected(List<ChatStorageItem> visibleItems) async {
    if (_selectedIds.isEmpty || _busy) {
      return;
    }
    final targets = visibleItems
        .where((item) => _selectedIds.contains(item.id))
        .toList();
    setState(() => _busy = true);
    var downloaded = 0;
    for (final item in targets) {
      final url = item.resolvedUrl;
      if (url == null || url.isEmpty) {
        continue;
      }
      final ok = await downloadMediaFile(url: url, fileName: item.title);
      if (ok) {
        downloaded += 1;
      }
    }
    if (mounted) {
      setState(() => _busy = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            downloaded > 0
                ? AppStrings.downloadStarted
                : AppStrings.downloadUnavailable,
          ),
        ),
      );
    }
  }

  void _previewPhoto(ChatStorageItem item) {
    final provider = AppAvatar.imageProviderFor(item.resolvedUrl);
    if (provider == null) {
      return;
    }
    showDialog<void>(
      context: context,
      builder: (dialogContext) => Dialog(
        backgroundColor: Colors.black,
        insetPadding: const EdgeInsets.all(16),
        child: Stack(
          children: [
            InteractiveViewer(
              child: Center(
                child: Image(
                  image: provider,
                  fit: BoxFit.contain,
                  errorBuilder: (_, _, _) => const Icon(
                    Icons.broken_image_outlined,
                    color: Colors.white70,
                    size: 48,
                  ),
                ),
              ),
            ),
            Positioned(
              top: 8,
              right: 8,
              child: IconButton(
                tooltip: AppStrings.cancel,
                onPressed: () => Navigator.pop(dialogContext),
                icon: const Icon(Icons.close, color: Colors.white),
                style: IconButton.styleFrom(backgroundColor: Colors.black54),
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _formatDate(DateTime? dt) {
    if (dt == null) {
      return '';
    }
    final local = dt.toLocal();
    final m = local.month.toString().padLeft(2, '0');
    final d = local.day.toString().padLeft(2, '0');
    return '${local.year}-$m-$d';
  }

  String _sortLabel(_StorageSortOrder order) {
    switch (order) {
      case _StorageSortOrder.newest:
        return AppStrings.sortNewest;
      case _StorageSortOrder.oldest:
        return AppStrings.sortOldest;
      case _StorageSortOrder.largest:
        return AppStrings.sortLargest;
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

    final visibleItems = _sortedItems(info);
    final validVisibleIds = visibleItems.map((e) => e.id).toSet();
    final selectedCount =
        _selectedIds.where((id) => validVisibleIds.contains(id)).length;
    final usedBytes = info.totalBytes;
    final scaleTotal = storage.totalBytes > usedBytes
        ? storage.totalBytes
        : usedBytes;

    return Scaffold(
      backgroundColor: AppColors.mainSurface,
      appBar: AppBar(
        title: Text(
          selectedCount > 0
              ? '$selectedCount selected'
              : (info.chatName.isEmpty
                  ? AppStrings.manageStorage
                  : info.chatName),
        ),
        actions: selectedCount > 0
            ? [
                IconButton(
                  tooltip: AppStrings.download,
                  onPressed: _busy ? null : () => _downloadSelected(visibleItems),
                  icon: const Icon(Icons.download_outlined),
                ),
                IconButton(
                  tooltip: AppStrings.delete,
                  onPressed: _busy ? null : _deleteSelected,
                  icon: const Icon(Icons.delete_outline),
                ),
                IconButton(
                  tooltip: AppStrings.clearSelection,
                  onPressed: () => setState(() => _selectedIds.clear()),
                  icon: const Icon(Icons.close),
                ),
              ]
            : null,
      ),
      body: Column(
        children: [
          if (_busy) const LinearProgressIndicator(),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
            child: Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: AppColors.secondarySurface,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: AppColors.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      AppAvatar(
                        name: info.chatName,
                        photoPath: info.photoPath,
                        radius: 24,
                        isGroup: info.isGroup,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              info.chatName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context)
                                  .textTheme
                                  .titleMedium
                                  ?.copyWith(
                                    color: AppColors.textPrimary,
                                    fontWeight: FontWeight.w700,
                                  ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '${AppStrings.usedSpace}: ${ChatStorageInfo.formatBytes(usedBytes)}',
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
                  const SizedBox(height: 12),
                  StorageUsageBar(
                    segments: [
                      StorageBarSegment(
                        color: AppColors.primary,
                        bytes: info.messageBytes,
                      ),
                      StorageBarSegment(
                        color: AppColors.accent,
                        bytes: info.imageBytes,
                      ),
                      StorageBarSegment(
                        color: const Color(0xFF7CB7C2),
                        bytes: info.voiceBytes,
                      ),
                    ],
                    totalBytes: usedBytes,
                    scaleTotalBytes: scaleTotal,
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 14,
                    runSpacing: 6,
                    children: [
                      _LegendDot(
                        color: AppColors.primary,
                        label:
                            '${AppStrings.messagesLabel}: ${ChatStorageInfo.formatBytes(info.messageBytes)}',
                      ),
                      _LegendDot(
                        color: AppColors.accent,
                        label:
                            '${AppStrings.photosTab}: ${ChatStorageInfo.formatBytes(info.imageBytes)}',
                      ),
                      _LegendDot(
                        color: const Color(0xFF7CB7C2),
                        label:
                            '${AppStrings.voiceMessagesLabel}: ${ChatStorageInfo.formatBytes(info.voiceBytes)}',
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
            child: Row(
              children: [
                Expanded(
                  child: HighlightTabBar<_StorageMediaFilter>(
                    options: [
                      HighlightTabOption<_StorageMediaFilter>(
                        value: _StorageMediaFilter.photos,
                        icon: Icons.photo_outlined,
                        label:
                            '${AppStrings.photosTab} (${info.imageItems.length})',
                      ),
                      HighlightTabOption<_StorageMediaFilter>(
                        value: _StorageMediaFilter.voice,
                        icon: Icons.mic_none_outlined,
                        label:
                            '${AppStrings.voiceTab} (${info.voiceItems.length})',
                      ),
                    ],
                    selected: _selectedFilter,
                    onChanged: (filter) {
                      setState(() {
                        _selectedFilter = filter;
                        _selectedIds.clear();
                      });
                    },
                  ),
                ),
                const SizedBox(width: 8),
                PopupMenuButton<_StorageSortOrder>(
                  tooltip: AppStrings.sortBy,
                  initialValue: _sortOrder,
                  onSelected: (value) => setState(() => _sortOrder = value),
                  itemBuilder: (context) => [
                    for (final order in _StorageSortOrder.values)
                      PopupMenuItem<_StorageSortOrder>(
                        value: order,
                        child: Row(
                          children: [
                            Icon(
                              _sortOrder == order
                                  ? Icons.check
                                  : Icons.sort,
                              size: 18,
                              color: AppColors.primaryDeep,
                            ),
                            const SizedBox(width: 8),
                            Text(_sortLabel(order)),
                          ],
                        ),
                      ),
                  ],
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.secondarySurface,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: AppColors.border),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.sort,
                          size: 18,
                          color: AppColors.primaryDeep,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          _sortLabel(_sortOrder),
                          style: Theme.of(context).textTheme.labelMedium?.copyWith(
                                color: AppColors.primaryDeep,
                                fontWeight: FontWeight.w600,
                              ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (selectedCount > 0)
            Container(
              width: double.infinity,
              margin: const EdgeInsets.fromLTRB(16, 0, 16, 10),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: AppColors.secondarySurface,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppColors.primary.withValues(alpha: 0.3)),
              ),
              child: Row(
                children: [
                  Text(
                    '$selectedCount selected',
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                          color: AppColors.primaryDeep,
                          fontWeight: FontWeight.w700,
                        ),
                  ),
                  const Spacer(),
                  TextButton.icon(
                    onPressed:
                        _busy ? null : () => _downloadSelected(visibleItems),
                    icon: const Icon(Icons.download_outlined, size: 18),
                    label: const Text(AppStrings.download),
                  ),
                  const SizedBox(width: 4),
                  TextButton.icon(
                    onPressed: _busy ? null : _deleteSelected,
                    style: TextButton.styleFrom(
                      foregroundColor: AppColors.error,
                    ),
                    icon: const Icon(Icons.delete_outline, size: 18),
                    label: const Text(AppStrings.delete),
                  ),
                ],
              ),
            ),
          Expanded(
            child: visibleItems.isEmpty
                ? EmptyState(
                    message: _selectedFilter == _StorageMediaFilter.photos
                        ? AppStrings.noPhotosInStorage
                        : AppStrings.noVoiceInStorage,
                    icon: _selectedFilter == _StorageMediaFilter.photos
                        ? Icons.photo_library_outlined
                        : Icons.mic_none_outlined,
                  )
                : ListView.separated(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
                    itemCount: visibleItems.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 8),
                    itemBuilder: (context, index) {
                      final item = visibleItems[index];
                      final isSelected = _selectedIds.contains(item.id);
                      final dateText = _formatDate(item.createdAt);
                      final sizeText = ChatStorageInfo.formatBytes(item.bytes);
                      final isPhoto =
                          _selectedFilter == _StorageMediaFilter.photos;
                      final provider = isPhoto
                          ? AppAvatar.imageProviderFor(item.resolvedUrl)
                          : null;

                      return Material(
                        color: isSelected
                            ? AppColors.secondarySurface
                            : AppColors.mainSurface,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                          side: BorderSide(
                            color: isSelected
                                ? AppColors.primary
                                : AppColors.border,
                          ),
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: ListTile(
                          leading: isPhoto
                              ? GestureDetector(
                                  onTap: provider != null
                                      ? () => _previewPhoto(item)
                                      : null,
                                  child: Container(
                                    width: 48,
                                    height: 48,
                                    decoration: BoxDecoration(
                                      color: AppColors.secondarySurface,
                                      borderRadius: BorderRadius.circular(10),
                                      border:
                                          Border.all(color: AppColors.border),
                                    ),
                                    clipBehavior: Clip.antiAlias,
                                    child: provider != null
                                        ? Image(
                                            image: provider,
                                            fit: BoxFit.cover,
                                            errorBuilder: (_, _, _) =>
                                                const Icon(
                                              Icons.image_outlined,
                                              color: AppColors.primaryDeep,
                                            ),
                                          )
                                        : const Icon(
                                            Icons.image_outlined,
                                            color: AppColors.primaryDeep,
                                          ),
                                  ),
                                )
                              : Container(
                                  width: 44,
                                  height: 44,
                                  decoration: BoxDecoration(
                                    color: AppColors.secondarySurface,
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: const Icon(
                                    Icons.graphic_eq,
                                    color: AppColors.primary,
                                  ),
                                ),
                          title: Text(
                            item.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                          subtitle: Text(
                            dateText.isEmpty
                                ? sizeText
                                : '$sizeText • $dateText',
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                          trailing: Checkbox(
                            value: isSelected,
                            onChanged: (_) => _toggleItem(item.id),
                          ),
                          onTap: () => _toggleItem(item.id),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

class _LegendDot extends StatelessWidget {
  const _LegendDot({
    required this.color,
    required this.label,
  });

  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(
            color: color,
            shape: BoxShape.circle,
          ),
        ),
        const SizedBox(width: 6),
        Text(
          label,
          style: Theme.of(context).textTheme.labelSmall?.copyWith(
                color: AppColors.textSecondary,
              ),
        ),
      ],
    );
  }
}
