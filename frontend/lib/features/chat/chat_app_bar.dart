import 'package:flutter/material.dart';

import '../../core/constants/app_strings.dart';
import '../../shared/widgets/app_avatar.dart';

class ChatAppBar extends StatelessWidget implements PreferredSizeWidget {
  const ChatAppBar({
    required this.name,
    required this.isFavourite,
    required this.onFavouriteChanged,
    this.photoPath,
    this.onTitleTap,
    super.key,
  });

  final String name;
  final String? photoPath;
  final bool isFavourite;
  final ValueChanged<bool> onFavouriteChanged;
  final VoidCallback? onTitleTap;

  @override
  Size get preferredSize => const Size.fromHeight(kToolbarHeight);

  @override
  Widget build(BuildContext context) {
    return AppBar(
      titleSpacing: 0,
      title: InkWell(
        onTap: onTitleTap,
        child: Row(
          children: [
            AppAvatar(name: name, photoPath: photoPath, radius: 20),
            const SizedBox(width: 12),
            Expanded(child: Text(name)),
          ],
        ),
      ),
      actions: [
        IconButton(
          tooltip: isFavourite ? AppStrings.removeFavorite : AppStrings.favorite,
          onPressed: () => onFavouriteChanged(!isFavourite),
          icon: Icon(isFavourite ? Icons.star : Icons.star_border),
          constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
        ),
      ],
    );
  }
}
