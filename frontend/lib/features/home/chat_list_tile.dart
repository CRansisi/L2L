import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../models/chat.dart';
import '../../shared/widgets/app_avatar.dart';

class ChatListTile extends StatelessWidget {
  const ChatListTile({
    required this.chat,
    required this.onTap,
    this.onLongPress,
    this.isSelected = false,
    super.key,
  });

  final Chat chat;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final bool isSelected;

  String _formatChatTime(DateTime? timestamp) {
    if (timestamp == null) {
      return '';
    }
    final local = timestamp.toLocal();
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final msgDay = DateTime(local.year, local.month, local.day);
    if (msgDay == today) {
      final hh = local.hour.toString().padLeft(2, '0');
      final mm = local.minute.toString().padLeft(2, '0');
      return '$hh:$mm';
    }
    final yesterday = today.subtract(const Duration(days: 1));
    if (msgDay == yesterday) {
      return 'Yesterday';
    }
    final dd = local.day.toString().padLeft(2, '0');
    final mo = local.month.toString().padLeft(2, '0');
    return '$dd/$mo';
  }

  Widget _buildSubtitlePreview(
    BuildContext context,
    Chat chat,
    String lastMsg,
    bool hasUnread,
  ) {
    final baseStyle = Theme.of(context).textTheme.bodySmall?.copyWith(
          color: hasUnread ? AppColors.textPrimary : AppColors.textSecondary,
          fontWeight: hasUnread ? FontWeight.w500 : FontWeight.w400,
        );
    final senderName = (chat.lastMessageSenderName ?? '').trim();
    final senderPrefix =
        chat.isGroup && senderName.isNotEmpty ? '$senderName: ' : '';

    final mime = (chat.lastMessageAttachmentMimeType ?? '').toLowerCase();
    final isImage = mime.startsWith('image/') ||
        lastMsg == '📷 Photo' ||
        lastMsg.startsWith('📷 ');
    final isDocument = !isImage &&
        ((mime.isNotEmpty && !mime.startsWith('audio/')) ||
            lastMsg.startsWith('📄 '));

    if (!isImage && !isDocument) {
      return Text(
        lastMsg.isEmpty ? '' : '$senderPrefix$lastMsg',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: baseStyle,
      );
    }

    final icon = isImage
        ? Icons.photo_outlined
        : Icons.insert_drive_file_outlined;
    final cleanLabel = isImage
        ? (lastMsg == '📷 Photo' || lastMsg.isEmpty
            ? 'Photo'
            : (lastMsg.startsWith('📷 ')
                ? lastMsg.substring(2).trim()
                : lastMsg))
        : (lastMsg.startsWith('📄 ')
            ? lastMsg.substring(2).trim()
            : ((chat.lastMessageAttachmentFileName ?? '').trim().isNotEmpty
                ? chat.lastMessageAttachmentFileName!.trim()
                : lastMsg));

    return Row(
      children: [
        if (senderPrefix.isNotEmpty)
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 140),
            child: Text(
              senderPrefix,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: baseStyle,
            ),
          ),
        Icon(
          icon,
          size: 15,
          color: hasUnread ? AppColors.textPrimary : AppColors.textSecondary,
        ),
        const SizedBox(width: 4),
        Expanded(
          child: Text(
            cleanLabel,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: baseStyle,
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final hasUnread = chat.unreadCount > 0;
    final lastMsg = (chat.lastMessage ?? '').trim();
    final timeLabel = _formatChatTime(chat.lastMessageAt);

    return ListTile(
      minTileHeight: 74,
      tileColor: isSelected ? AppColors.primary.withValues(alpha: 0.14) : null,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      leading: Stack(
        clipBehavior: Clip.none,
        children: [
          AppAvatar(
            name: chat.name,
            photoPath: chat.photoPath,
            radius: 26,
            isGroup: chat.isGroup,
          ),
          if (isSelected)
            Positioned(
              right: -2,
              bottom: -2,
              child: Container(
                width: 22,
                height: 22,
                decoration: BoxDecoration(
                  color: AppColors.primary,
                  shape: BoxShape.circle,
                  border: Border.all(color: AppColors.mainSurface, width: 2),
                ),
                child: const Icon(
                  Icons.check,
                  size: 13,
                  color: Colors.white,
                ),
              ),
            ),
        ],
      ),
      title: Row(
        children: [
          Expanded(
            child: Text(
              chat.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    color: AppColors.textPrimary,
                    fontWeight: hasUnread ? FontWeight.w700 : FontWeight.w600,
                  ),
            ),
          ),
          if (chat.isFavourite)
            const Padding(
              padding: EdgeInsets.only(left: 6),
              child: Icon(Icons.star, size: 17, color: AppColors.star),
            ),
        ],
      ),
      subtitle: (lastMsg.isNotEmpty || timeLabel.isNotEmpty)
          ? Padding(
              padding: const EdgeInsets.only(top: 3),
              child: Row(
                children: [
                  Expanded(
                    child: _buildSubtitlePreview(
                      context,
                      chat,
                      lastMsg,
                      hasUnread,
                    ),
                  ),
                  if (timeLabel.isNotEmpty) ...[
                    const SizedBox(width: 8),
                    Text(
                      timeLabel,
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                            color: hasUnread
                                ? AppColors.primaryDeep
                                : AppColors.textSecondary,
                            fontWeight:
                                hasUnread ? FontWeight.w600 : FontWeight.w400,
                          ),
                    ),
                  ],
                ],
              ),
            )
          : null,
      trailing: (chat.isMuted || chat.isPinned || hasUnread)
          ? Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (chat.isMuted)
                  const Padding(
                    padding: EdgeInsets.only(right: 4),
                    child: Icon(
                      Icons.notifications_off_outlined,
                      size: 17,
                      color: AppColors.textSecondary,
                    ),
                  ),
                if (chat.isPinned)
                  const Padding(
                    padding: EdgeInsets.only(right: 4),
                    child: Icon(
                      Icons.push_pin,
                      size: 16,
                      color: AppColors.textSecondary,
                    ),
                  ),
                if (hasUnread)
                  Container(
                    constraints: const BoxConstraints(
                      minWidth: 24,
                      minHeight: 24,
                    ),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 7,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.primary,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      '${chat.unreadCount}',
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                            color: Colors.white,
                            fontWeight: FontWeight.w700,
                          ),
                    ),
                  ),
              ],
            )
          : null,
      onTap: onTap,
      onLongPress: onLongPress,
    );
  }
}
