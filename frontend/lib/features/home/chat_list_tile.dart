import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../models/chat.dart';
import '../../shared/widgets/app_avatar.dart';

class ChatListTile extends StatelessWidget {
  const ChatListTile({
    required this.chat,
    required this.onTap,
    super.key,
  });

  final Chat chat;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final hasUnread = chat.unreadCount > 0;
    return ListTile(
      minTileHeight: 74,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      leading: AppAvatar(
        name: chat.name,
        photoPath: chat.photoPath,
        radius: 26,
        isGroup: chat.isGroup,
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
      subtitle: Padding(
        padding: const EdgeInsets.only(top: 2),
        child: Text(
          chat.lastMessage ?? '',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: hasUnread
                    ? AppColors.textPrimary
                    : AppColors.textSecondary,
                fontWeight: hasUnread ? FontWeight.w500 : FontWeight.w400,
              ),
        ),
      ),
      trailing: hasUnread
          ? Container(
              constraints: const BoxConstraints(minWidth: 24, minHeight: 24),
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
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
            )
          : null,
      onTap: onTap,
    );
  }
}
