import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/constants/app_strings.dart';
import '../../core/router/route_names.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/notification_feedback_service.dart';
import '../../providers/chats_provider.dart';
import '../../providers/filter_provider.dart';
import '../../shared/widgets/empty_state.dart';
import 'add_favourites_sheet.dart';
import 'chat_filter_empty_state.dart';
import 'chat_list_tile.dart';
import 'filter_chips.dart';
import 'search_field.dart';

class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  final _searchController = TextEditingController();
  String _query = '';
  final Set<String> _selectedChatIds = <String>{};

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _toggleSelection(String chatId) {
    setState(() {
      if (_selectedChatIds.contains(chatId)) {
        _selectedChatIds.remove(chatId);
      } else {
        _selectedChatIds.add(chatId);
      }
    });
  }

  Future<void> _handlePinSelected(
    Set<String> selectedIds,
    bool allPinned,
  ) async {
    await ref
        .read(chatsProvider.notifier)
        .setPinnedChats(selectedIds, !allPinned);
    if (!mounted) {
      return;
    }
    setState(() => _selectedChatIds.clear());
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          allPinned
              ? (selectedIds.length == 1
                  ? 'Chat unpinned.'
                  : '${selectedIds.length} chats unpinned.')
              : (selectedIds.length == 1
                  ? 'Chat pinned.'
                  : '${selectedIds.length} chats pinned.'),
        ),
      ),
    );
  }

  Future<void> _handleMuteSelected(
    Set<String> selectedIds,
    bool allMuted,
  ) async {
    if (!allMuted) {
      final confirm = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Mute notifications?'),
          content: Text(
            selectedIds.length == 1
                ? 'Notifications for this chat will be muted.'
                : 'Notifications for ${selectedIds.length} selected chats will be muted.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text(AppStrings.cancel),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Mute'),
            ),
          ],
        ),
      );
      if (confirm != true || !mounted) {
        return;
      }
    }

    await ref
        .read(chatsProvider.notifier)
        .setMutedChats(selectedIds, !allMuted);
    if (!mounted) {
      return;
    }
    setState(() => _selectedChatIds.clear());
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          allMuted
              ? 'Notifications unmuted.'
              : 'Notifications muted.',
        ),
      ),
    );
  }

  Future<void> _handleDeleteSelected(Set<String> selectedIds) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(
          selectedIds.length == 1
              ? 'Delete this chat?'
              : 'Delete ${selectedIds.length} selected chats?',
        ),
        content: const Text(
          'Messages in this chat will be cleared from your chat list.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text(AppStrings.cancel),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.error),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text(AppStrings.delete),
          ),
        ],
      ),
    );
    if (confirm != true || !mounted) {
      return;
    }

    await ref.read(chatsProvider.notifier).deleteChats(selectedIds);
    if (!mounted) {
      return;
    }
    setState(() => _selectedChatIds.clear());
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          selectedIds.length == 1
              ? 'Chat deleted.'
              : '${selectedIds.length} chats deleted.',
        ),
      ),
    );
  }

  Future<void> _openAddToFavourites() {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => const AddFavouritesSheet(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final chats = ref.watch(chatsProvider);
    final isLoadingChats = ref.read(chatsProvider.notifier).isLoading;
    final filter = ref.watch(filterProvider);
    final availableIds = chats.map((c) => c.id).toSet();
    final activeSelectedIds = _selectedChatIds.intersection(availableIds);
    final inSelectionMode = activeSelectedIds.isNotEmpty;
    final selectedChats = chats
        .where((c) => activeSelectedIds.contains(c.id))
        .toList();
    final allPinned =
        selectedChats.isNotEmpty && selectedChats.every((c) => c.isPinned);
    final allMuted =
        selectedChats.isNotEmpty && selectedChats.every((c) => c.isMuted);

    final matchingChats = chats.where((chat) {
      switch (filter) {
        case ChatFilter.all:
          return true;
        case ChatFilter.unread:
          return chat.unreadCount > 0;
        case ChatFilter.favourites:
          return chat.isFavourite;
        case ChatFilter.groups:
          return chat.isGroup;
      }
    });
    final visibleChats = matchingChats
        .where((chat) => chat.name.toLowerCase().contains(_query.toLowerCase()))
        .toList();

    return PopScope(
      canPop: !inSelectionMode,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && inSelectionMode) {
          setState(() => _selectedChatIds.clear());
        }
      },
      child: Scaffold(
      backgroundColor: AppColors.mainSurface,
      appBar: inSelectionMode
          ? AppBar(
              leading: IconButton(
                tooltip: AppStrings.clearSelection,
                onPressed: () => setState(() => _selectedChatIds.clear()),
                icon: const Icon(Icons.arrow_back),
              ),
              title: Text('${activeSelectedIds.length}'),
              actions: [
                IconButton(
                  tooltip: allPinned ? 'Unpin' : 'Pin',
                  onPressed: () =>
                      _handlePinSelected(activeSelectedIds, allPinned),
                  icon: Icon(
                    allPinned ? Icons.push_pin : Icons.push_pin_outlined,
                  ),
                ),
                IconButton(
                  tooltip: AppStrings.delete,
                  onPressed: () => _handleDeleteSelected(activeSelectedIds),
                  icon: const Icon(Icons.delete_outline),
                ),
                IconButton(
                  tooltip: allMuted ? 'Unmute' : 'Mute',
                  onPressed: () =>
                      _handleMuteSelected(activeSelectedIds, allMuted),
                  icon: Icon(
                    allMuted
                        ? Icons.notifications_active_outlined
                        : Icons.notifications_off_outlined,
                  ),
                ),
              ],
            )
          : AppBar(
              title: const Text(AppStrings.home),
        actions: [
          ValueListenableBuilder<Color?>(
            valueListenable:
                NotificationFeedbackService.instance.activeLedBlink,
            builder: (_, color, _) {
              if (color == null) {
                return const SizedBox.shrink();
              }
              return Padding(
                padding: const EdgeInsets.only(right: 6),
                child: Center(
                  child: Container(
                    width: 11,
                    height: 11,
                    decoration: BoxDecoration(
                      color: color,
                      shape: BoxShape.circle,
                      boxShadow: [
                        BoxShadow(
                          color: color.withValues(alpha: 0.75),
                          blurRadius: 8,
                          spreadRadius: 2,
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
          IconButton(
            tooltip: AppStrings.settings,
            onPressed: () => context.push(RouteNames.settings),
            icon: const Icon(Icons.settings_outlined),
          ),
        ],
      ),
      body: Column(
        children: [
          Container(
            color: AppColors.mainSurface,
            child: Column(
              children: [
                SearchField(
                  controller: _searchController,
                  onChanged: (query) => setState(() => _query = query),
                ),
                const FilterChips(),
                const Divider(height: 1),
              ],
            ),
          ),
          Expanded(
            child: visibleChats.isEmpty
                ? (isLoadingChats && _query.isEmpty && filter == ChatFilter.all
                    ? const Center(
                        child: SizedBox(
                          width: 28,
                          height: 28,
                          child: CircularProgressIndicator(
                            strokeWidth: 2.5,
                            color: AppColors.primary,
                          ),
                        ),
                      )
                    : (_query.isEmpty && filter != ChatFilter.all
                        ? ChatFilterEmptyState(
                            filter: filter,
                            onViewAllChats: () => ref
                                .read(filterProvider.notifier)
                                .select(ChatFilter.all),
                            onAddToFavourites: _openAddToFavourites,
                            onCreateGroup: () =>
                                context.push(RouteNames.createGroup),
                          )
                        : EmptyState(
                            message: _query.isEmpty
                                ? AppStrings.noChats
                                : AppStrings.noResults,
                            icon: Icons.chat_bubble_outline,
                            actionLabel: _query.isNotEmpty
                                ? AppStrings.clearSearch
                                : null,
                            onAction: _query.isNotEmpty
                                ? () {
                                    _searchController.clear();
                                    setState(() => _query = '');
                                  }
                                : null,
                          )))
                : ListView.separated(
                    itemCount: visibleChats.length,
                    separatorBuilder: (_, _) => const Divider(indent: 80),
                    itemBuilder: (context, index) {
                      final chat = visibleChats[index];
                      final selected = activeSelectedIds.contains(chat.id);
                      return ChatListTile(
                        chat: chat,
                        isSelected: selected,
                        onLongPress: () => _toggleSelection(chat.id),
                        onTap: inSelectionMode
                            ? () => _toggleSelection(chat.id)
                            : () => context.push(
                                  RouteNames.chat.replaceFirst(
                                    ':id',
                                    Uri.encodeComponent(chat.id),
                                  ),
                                ),
                      );
                    },
                  ),
          ),
        ],
      ),
      floatingActionButton: Container(
        width: 58,
        height: 58,
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              Color(0xFF14A3B8),
              AppColors.primary,
              AppColors.primaryDeep,
            ],
          ),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: Colors.white.withValues(alpha: 0.24),
            width: 1,
          ),
          boxShadow: [
            BoxShadow(
              color: AppColors.primary.withValues(alpha: 0.34),
              blurRadius: 16,
              offset: const Offset(0, 6),
            ),
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.08),
              blurRadius: 4,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: FloatingActionButton(
          tooltip: AppStrings.contacts,
          elevation: 0,
          hoverElevation: 0,
          focusElevation: 0,
          highlightElevation: 0,
          backgroundColor: Colors.transparent,
          foregroundColor: Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
          ),
          onPressed: () => context.push(RouteNames.contacts),
          child: const Icon(Icons.add_comment_outlined, size: 25),
        ),
      ),
    ),
    );
  }
}
