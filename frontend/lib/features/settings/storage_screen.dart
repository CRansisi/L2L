import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/constants/app_strings.dart';
import '../../core/router/route_names.dart';
import '../../core/theme/app_colors.dart';
import '../../models/chat_storage_info.dart';
import '../../providers/storage_provider.dart';
import '../../shared/widgets/app_avatar.dart';
import '../../shared/widgets/empty_state.dart';

class StorageScreen extends ConsumerWidget {
  const StorageScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final storage = ref.watch(storageProvider);
    final totalBytes = storage.totalBytes;

    return Scaffold(
      backgroundColor: AppColors.mainSurface,
      appBar: AppBar(title: const Text(AppStrings.storage)),
      body: RefreshIndicator(
        onRefresh: () => ref.read(storageProvider.notifier).refresh(),
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            _StorageSummaryCard(storage: storage),
            const SizedBox(height: 20),
            Row(
              children: [
                Text(
                  AppStrings.chatsStorageBreakdown,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        color: AppColors.primaryDeep,
                        fontWeight: FontWeight.w700,
                      ),
                ),
                const Spacer(),
                if (storage.isLoading)
                  const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
              ],
            ),
            const SizedBox(height: 10),
            if (storage.chats.isEmpty)
              const SizedBox(
                height: 240,
                child: EmptyState(
                  message: AppStrings.noStorage,
                  icon: Icons.storage_outlined,
                ),
              )
            else
              Material(
                color: AppColors.mainSurface,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                  side: const BorderSide(color: AppColors.border),
                ),
                clipBehavior: Clip.antiAlias,
                child: Column(
                  children: [
                    for (var i = 0; i < storage.chats.length; i++) ...[
                      if (i > 0) const Divider(indent: 76),
                      _ChatStorageTile(
                        info: storage.chats[i],
                        totalBytes: totalBytes,
                        onTap: () => context.push(
                          RouteNames.storageDetail.replaceFirst(
                            ':id',
                            Uri.encodeComponent(storage.chats[i].chatId),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _StorageSummaryCard extends StatelessWidget {
  const _StorageSummaryCard({required this.storage});

  final StorageState storage;

  static const _visibleCategories = [
    StorageCategory.messages,
    StorageCategory.images,
    StorageCategory.voice,
  ];

  static const _categoryColors = {
    StorageCategory.messages: AppColors.primary,
    StorageCategory.images: AppColors.accent,
    StorageCategory.voice: Color(0xFF7CB7C2),
  };

  @override
  Widget build(BuildContext context) {
    final total = storage.totalBytes;
    return Container(
      padding: const EdgeInsets.all(18),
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
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: AppColors.primary,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Icon(
                  Icons.sd_storage_outlined,
                  color: Colors.white,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      AppStrings.totalUsed,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color: AppColors.textSecondary,
                            fontWeight: FontWeight.w600,
                          ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      ChatStorageInfo.formatBytes(total),
                      style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                            color: AppColors.textPrimary,
                            fontWeight: FontWeight.w700,
                          ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          StorageUsageBar(
            segments: [
              for (final cat in _visibleCategories)
                StorageBarSegment(
                  color: _categoryColors[cat]!,
                  bytes: storage.bytesForCategory(cat),
                ),
            ],
            totalBytes: total,
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 14,
            runSpacing: 6,
            children: _visibleCategories.map((cat) {
              final bytes = storage.bytesForCategory(cat);
              final label = cat == StorageCategory.images
                  ? AppStrings.photosTab
                  : cat.label;
              return Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 10,
                    height: 10,
                    decoration: BoxDecoration(
                      color: _categoryColors[cat],
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    '$label: ${ChatStorageInfo.formatBytes(bytes)}',
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          color: AppColors.textSecondary,
                        ),
                  ),
                ],
              );
            }).toList(),
          ),
        ],
      ),
    );
  }
}

class StorageBarSegment {
  const StorageBarSegment({required this.color, required this.bytes});

  final Color color;
  final int bytes;
}

class StorageUsageBar extends StatelessWidget {
  const StorageUsageBar({
    required this.segments,
    required this.totalBytes,
    this.scaleTotalBytes,
    super.key,
  });

  final List<StorageBarSegment> segments;
  final int totalBytes;
  final int? scaleTotalBytes;

  @override
  Widget build(BuildContext context) {
    final active = segments.where((s) => s.bytes > 0).toList();
    final denom = (scaleTotalBytes != null && scaleTotalBytes! > totalBytes)
        ? scaleTotalBytes!
        : totalBytes;
    final remaining = denom > totalBytes ? denom - totalBytes : 0;
    return ClipRRect(
      borderRadius: BorderRadius.circular(6),
      child: SizedBox(
        height: 10,
        child: totalBytes <= 0 || active.isEmpty
            ? Container(color: AppColors.primaryBackground)
            : Row(
                children: [
                  for (final seg in active)
                    Expanded(
                      flex: seg.bytes,
                      child: Container(color: seg.color),
                    ),
                  if (remaining > 0)
                    Expanded(
                      flex: remaining,
                      child: Container(color: AppColors.primaryBackground),
                    ),
                ],
              ),
      ),
    );
  }
}

class _ChatStorageTile extends StatelessWidget {
  const _ChatStorageTile({
    required this.info,
    required this.totalBytes,
    required this.onTap,
  });

  final ChatStorageInfo info;
  final int totalBytes;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final messageLabel =
        '${info.messageCount} ${info.messageCount == 1 ? 'message' : 'messages'}';
    return ListTile(
      minTileHeight: 72,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
      leading: AppAvatar(
        name: info.chatName,
        photoPath: info.photoPath,
        radius: 24,
        isGroup: info.isGroup,
      ),
      title: Text(
        info.chatName,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: Theme.of(context).textTheme.titleMedium?.copyWith(
              color: AppColors.textPrimary,
              fontWeight: FontWeight.w600,
            ),
      ),
      subtitle: Text(
        messageLabel,
        style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: AppColors.textSecondary,
            ),
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            ChatStorageInfo.formatBytes(info.totalBytes),
            style: Theme.of(context).textTheme.labelLarge?.copyWith(
                  color: AppColors.primaryDeep,
                  fontWeight: FontWeight.w600,
                ),
          ),
          const SizedBox(width: 4),
          const Icon(Icons.chevron_right, color: AppColors.textSecondary),
        ],
      ),
      onTap: onTap,
    );
  }
}
