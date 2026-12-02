import 'package:flutter/material.dart';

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
    return ListTile(
      minTileHeight: 72,
      leading: AppAvatar(name: chat.name, photoPath: chat.photoPath),
      title: Row(
        children: [
          Expanded(child: Text(chat.name)),
          if (chat.isFavourite) const Icon(Icons.star, size: 18),
        ],
      ),
      subtitle: Text(chat.lastMessage ?? ''),
      trailing: chat.unreadCount == 0
          ? null
          : CircleAvatar(
              radius: 12,
              child: Text('${chat.unreadCount}'),
            ),
      onTap: onTap,
    );
  }
}
