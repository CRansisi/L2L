import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/constants/app_strings.dart';
import '../../core/theme/app_colors.dart';
import '../../models/chat.dart';
import '../../providers/backend_providers.dart';
import '../../providers/chats_provider.dart';
import '../../shared/widgets/app_avatar.dart';
import '../../shared/widgets/primary_button.dart';

/// Modal sheet allowing users to pick people or groups to include in Favourites.
class AddFavouritesSheet extends ConsumerStatefulWidget {
  const AddFavouritesSheet({super.key});

  @override
  ConsumerState<AddFavouritesSheet> createState() => _AddFavouritesSheetState();
}

class _AddFavouritesSheetState extends ConsumerState<AddFavouritesSheet> {
  final _searchController = TextEditingController();
  late final Set<String> _selectedIds;
  String _query = '';
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _selectedIds = {
      for (final chat in ref.read(chatsProvider))
        if (chat.isFavourite) chat.id,
    };
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving) {
      return;
    }
    setState(() => _saving = true);

    final chats = ref.read(chatsProvider);
    final chatsNotifier = ref.read(chatsProvider.notifier);
    final repo = ref.read(repositoryProvider);
    final changed = <({Chat chat, bool value})>[];

    for (final chat in chats) {
      final wantFav = _selectedIds.contains(chat.id);
      if (wantFav != chat.isFavourite) {
        changed.add((chat: chat, value: wantFav));
        chatsNotifier.setFavouriteLocally(chat.id, wantFav);
      }
    }

    if (repo != null && repo.isSignedIn && changed.isNotEmpty) {
      try {
        for (final item in changed) {
          await repo.setFavourite(item.chat.id, item.value);
        }
        await chatsNotifier.refresh();
      } catch (_) {
        for (final item in changed) {
          chatsNotifier.setFavouriteLocally(item.chat.id, !item.value);
        }
        if (mounted) {
          setState(() => _saving = false);
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text(AppStrings.actionFailed)),
          );
        }
        return;
      }
    }

    if (mounted) {
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final chats = ref.watch(chatsProvider);
    final q = _query.trim().toLowerCase();
    final filtered = q.isEmpty
        ? chats
        : chats.where((c) => c.name.toLowerCase().contains(q)).toList();

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.88,
      minChildSize: 0.55,
      maxChildSize: 0.96,
      builder: (context, scrollController) => Material(
        color: AppColors.mainSurface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
        clipBehavior: Clip.antiAlias,
        child: SafeArea(
          top: false,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 12, 16, 4),
                child: Row(
                  children: [
                    IconButton(
                      tooltip: AppStrings.cancel,
                      onPressed:
                          _saving ? null : () => Navigator.of(context).pop(),
                      icon: const Icon(Icons.close),
                    ),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Text(
                        AppStrings.addToFavourites,
                        style: Theme.of(context).textTheme.titleLarge?.copyWith(
                              fontWeight: FontWeight.w600,
                              color: AppColors.textPrimary,
                            ),
                      ),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 6, 16, 12),
                child: TextField(
                  controller: _searchController,
                  onChanged: (value) => setState(() => _query = value),
                  decoration: InputDecoration(
                    hintText: AppStrings.searchChatsHint,
                    prefixIcon: const Icon(
                      Icons.search,
                      color: AppColors.textSecondary,
                    ),
                    filled: true,
                    fillColor: AppColors.mainSurface,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 12,
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(26),
                      borderSide: const BorderSide(
                        color: AppColors.primary,
                        width: 1.4,
                      ),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(26),
                      borderSide: const BorderSide(
                        color: AppColors.primary,
                        width: 2,
                      ),
                    ),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 12,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.secondarySurface,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Text(
                    AppStrings.addToFavouritesInfo,
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          color: AppColors.textPrimary,
                          height: 1.35,
                        ),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                child: Text(
                  AppStrings.recentChats,
                  style: Theme.of(context).textTheme.labelLarge?.copyWith(
                        color: AppColors.textSecondary,
                        fontWeight: FontWeight.w600,
                      ),
                ),
              ),
              Expanded(
                child: filtered.isEmpty
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Text(
                            chats.isEmpty
                                ? AppStrings.noChats
                                : AppStrings.noResults,
                            style: Theme.of(context)
                                .textTheme
                                .bodyMedium
                                ?.copyWith(color: AppColors.textSecondary),
                          ),
                        ),
                      )
                    : ListView.builder(
                        controller: scrollController,
                        itemCount: filtered.length,
                        itemBuilder: (context, index) {
                          final chat = filtered[index];
                          final isSelected = _selectedIds.contains(chat.id);
                          final subtitle = (chat.lastMessage ?? '').trim();
                          return CheckboxListTile(
                            value: isSelected,
                            activeColor: AppColors.primary,
                            controlAffinity: ListTileControlAffinity.leading,
                            onChanged: _saving
                                ? null
                                : (checked) {
                                    setState(() {
                                      if (checked ?? false) {
                                        _selectedIds.add(chat.id);
                                      } else {
                                        _selectedIds.remove(chat.id);
                                      }
                                    });
                                  },
                            title: Row(
                              children: [
                                AppAvatar(
                                  name: chat.name,
                                  photoPath: chat.photoPath,
                                  radius: 21,
                                  isGroup: chat.isGroup,
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        chat.name,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w600,
                                          color: AppColors.textPrimary,
                                        ),
                                      ),
                                      if (subtitle.isNotEmpty)
                                        Text(
                                          subtitle,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: Theme.of(context)
                                              .textTheme
                                              .bodySmall
                                              ?.copyWith(
                                                color: AppColors.textSecondary,
                                              ),
                                        ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          );
                        },
                      ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                child: PrimaryButton(
                  label: AppStrings.done,
                  onPressed: _saving ? null : _save,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
