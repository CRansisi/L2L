import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/constants/app_strings.dart';
import '../../core/theme/app_colors.dart';
import '../../models/chat.dart';
import '../../providers/chats_provider.dart';
import '../../providers/filter_provider.dart';

/// Computes per-category unread chat counts (counting chats, not messages).
int categoryUnreadCount(List<Chat> chats, ChatFilter filter) {
  switch (filter) {
    case ChatFilter.all:
      return 0;
    case ChatFilter.unread:
      return chats.where((c) => c.unreadCount > 0).length;
    case ChatFilter.favourites:
      return chats.where((c) => c.isFavourite && c.unreadCount > 0).length;
    case ChatFilter.groups:
      return chats.where((c) => c.isGroup && c.unreadCount > 0).length;
  }
}

class FilterChips extends ConsumerWidget {
  const FilterChips({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selected = ref.watch(filterProvider);
    final chats = ref.watch(chatsProvider);
    final notifier = ref.read(filterProvider.notifier);

    final labels = {
      ChatFilter.all: AppStrings.all,
      ChatFilter.unread: AppStrings.unread,
      ChatFilter.favourites: AppStrings.favourites,
      ChatFilter.groups: AppStrings.groups,
    };

    final filters = ChatFilter.values;

    return SizedBox(
      width: double.infinity,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 4, 14, 10),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (var i = 0; i < filters.length; i++) ...[
                if (i > 0) const SizedBox(width: 6),
                Builder(
                  builder: (context) {
                    final filter = filters[i];
                    final isSelected = selected == filter;
                    final count = categoryUnreadCount(chats, filter);
                    return Material(
                      color: Colors.transparent,
                      borderRadius: BorderRadius.circular(20),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(20),
                        onTap: () => notifier.select(filter),
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 150),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 11,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: isSelected
                                ? AppColors.primary
                                : AppColors.secondarySurface,
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(
                              color: isSelected
                                  ? AppColors.primary
                                  : AppColors.border,
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                labels[filter]!,
                                softWrap: false,
                                style: Theme.of(context)
                                    .textTheme
                                    .labelLarge
                                    ?.copyWith(
                                      fontSize: 13,
                                      color: isSelected
                                          ? Colors.white
                                          : AppColors.textPrimary,
                                      fontWeight: FontWeight.w600,
                                    ),
                              ),
                              if (count > 0) ...[
                                const SizedBox(width: 4),
                                Text(
                                  '$count',
                                  softWrap: false,
                                  style: Theme.of(context)
                                      .textTheme
                                      .labelMedium
                                      ?.copyWith(
                                        fontSize: 12,
                                        color: isSelected
                                            ? Colors.white.withValues(alpha: 0.9)
                                            : AppColors.textSecondary,
                                        fontWeight: FontWeight.w600,
                                      ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
