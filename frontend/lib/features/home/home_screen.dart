import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/constants/app_strings.dart';
import '../../core/router/route_names.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/notification_feedback_service.dart';
import '../../models/contact.dart';
import '../../providers/backend_providers.dart';
import '../../providers/chats_provider.dart';
import '../../providers/contacts_provider.dart';
import '../../providers/filter_provider.dart';
import '../../shared/widgets/empty_state.dart';
import '../contacts/contact_tile.dart';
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
          backgroundColor: AppColors.mainSurface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(24),
          ),
          titlePadding: const EdgeInsets.fromLTRB(24, 22, 24, 10),
          contentPadding: const EdgeInsets.fromLTRB(24, 0, 24, 12),
          actionsPadding: const EdgeInsets.fromLTRB(16, 4, 20, 16),
          title: Text(
            'Mute notifications?',
            style: Theme.of(dialogContext).textTheme.titleLarge?.copyWith(
                  fontSize: 20,
                  fontWeight: FontWeight.w500,
                  color: AppColors.textPrimary,
                ),
          ),
          content: Text(
            selectedIds.length == 1
                ? 'Notifications for this chat will be muted.'
                : 'Notifications for ${selectedIds.length} selected chats will be muted.',
            style: Theme.of(dialogContext).textTheme.bodyMedium?.copyWith(
                  color: AppColors.textSecondary,
                ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text(
                AppStrings.cancel,
                style: TextStyle(
                  color: AppColors.primary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text(
                'Mute',
                style: TextStyle(
                  color: AppColors.primary,
                  fontWeight: FontWeight.w600,
                ),
              ),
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
    final chats = ref.read(chatsProvider);
    final selectedChats =
        chats.where((c) => selectedIds.contains(c.id)).toList();
    final groupCount = selectedChats.where((c) => c.isGroup).length;
    final allGroups =
        selectedChats.isNotEmpty && groupCount == selectedChats.length;
    final hasGroups = groupCount > 0;

    final titleText = selectedIds.length == 1
        ? (allGroups ? 'Delete this group?' : 'Delete this chat?')
        : (allGroups
            ? 'Delete ${selectedIds.length} groups?'
            : 'Delete ${selectedIds.length} chats?');
    final deleteLabel = selectedIds.length == 1
        ? (allGroups ? 'Delete group' : 'Delete chat')
        : (allGroups ? 'Delete groups' : 'Delete chats');
    final checkboxLabel = selectedIds.length == 1
        ? 'Also leave group'
        : (allGroups ? 'Also leave groups' : 'Also leave selected groups');

    var leaveGroups = false;
    final result = await showDialog<({bool confirm, bool leaveGroups})>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          backgroundColor: AppColors.mainSurface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(24),
          ),
          titlePadding: EdgeInsets.fromLTRB(
            24,
            22,
            24,
            hasGroups ? 12 : 20,
          ),
          contentPadding: const EdgeInsets.fromLTRB(16, 0, 24, 8),
          actionsPadding: const EdgeInsets.fromLTRB(16, 4, 20, 16),
          title: Text(
            titleText,
            style: Theme.of(dialogContext).textTheme.titleLarge?.copyWith(
                  fontSize: 20,
                  fontWeight: FontWeight.w500,
                  color: AppColors.textPrimary,
                ),
          ),
          content: !hasGroups
              ? null
              : InkWell(
                  borderRadius: BorderRadius.circular(10),
                  onTap: () =>
                      setDialogState(() => leaveGroups = !leaveGroups),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Checkbox(
                          value: leaveGroups,
                          activeColor: AppColors.primary,
                          onChanged: (val) => setDialogState(
                            () => leaveGroups = val ?? false,
                          ),
                        ),
                        const SizedBox(width: 4),
                        Flexible(
                          child: Text(
                            checkboxLabel,
                            style: Theme.of(dialogContext)
                                .textTheme
                                .bodyMedium
                                ?.copyWith(color: AppColors.textPrimary),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text(
                AppStrings.cancel,
                style: TextStyle(
                  color: AppColors.primary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            TextButton(
              onPressed: () => Navigator.pop(
                dialogContext,
                (confirm: true, leaveGroups: leaveGroups),
              ),
              child: Text(
                deleteLabel,
                style: const TextStyle(
                  color: AppColors.error,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    );
    if (result == null || !result.confirm || !mounted) {
      return;
    }

    await ref
        .read(chatsProvider.notifier)
        .deleteChats(selectedIds, leaveGroups: result.leaveGroups);
    if (!mounted) {
      return;
    }
    setState(() => _selectedChatIds.clear());
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          selectedIds.length == 1
              ? (allGroups ? 'Group deleted.' : 'Chat deleted.')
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

  Future<void> _openContactChat(String contactId) async {
    final existing = ref
        .read(chatsProvider)
        .where((c) => !c.isGroup && c.otherUserId == contactId)
        .firstOrNull;
    if (existing != null) {
      if (mounted) {
        context.push(
          RouteNames.chat.replaceFirst(
            ':id',
            Uri.encodeComponent(existing.id),
          ),
        );
      }
      return;
    }
    final repo = ref.read(repositoryProvider);
    if (repo == null) {
      return;
    }
    try {
      final conversationId = await repo.createDirect(contactId);
      ref
          .read(chatsProvider.notifier)
          .trackUnmessagedDirectChat(conversationId);
      if (mounted) {
        context.push(
          RouteNames.chat.replaceFirst(
            ':id',
            Uri.encodeComponent(conversationId),
          ),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text(AppStrings.actionFailed)),
        );
      }
    }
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
    final trimmedQuery = _query.trim();
    final queryLower = trimmedQuery.toLowerCase();
    final visibleChats = matchingChats
        .where(
          (chat) =>
              queryLower.isEmpty ||
              chat.name.toLowerCase().contains(queryLower) ||
              (chat.otherUserPhone ?? '').toLowerCase().contains(queryLower),
        )
        .toList();

    final showContactResults =
        trimmedQuery.isNotEmpty && filter == ChatFilter.all && !inSelectionMode;
    final contacts = showContactResults
        ? ref.watch(contactsProvider)
        : const <Contact>[];
    final existingDirectUserIds = visibleChats
        .where((c) => !c.isGroup && c.otherUserId != null)
        .map((c) => c.otherUserId!)
        .toSet();
    final matchingContacts = showContactResults
        ? contacts
            .where(
              (contact) =>
                  !existingDirectUserIds.contains(contact.id) &&
                  contact.name.toLowerCase().contains(queryLower),
            )
            .toList()
        : const <Contact>[];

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
            child: visibleChats.isEmpty && matchingContacts.isEmpty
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
                : ListView(
                    children: [
                      for (var i = 0; i < visibleChats.length; i++) ...[
                        if (i > 0) const Divider(indent: 80),
                        Builder(
                          builder: (context) {
                            final chat = visibleChats[i];
                            final selected =
                                activeSelectedIds.contains(chat.id);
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
                      ],
                      if (matchingContacts.isNotEmpty) ...[
                        if (visibleChats.isNotEmpty)
                          const Divider(height: 1),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
                          child: Text(
                            'Contacts on Link2Lanka',
                            style: Theme.of(context)
                                .textTheme
                                .labelMedium
                                ?.copyWith(
                                  color: AppColors.textSecondary,
                                  fontWeight: FontWeight.w700,
                                ),
                          ),
                        ),
                        for (var i = 0; i < matchingContacts.length; i++) ...[
                          if (i > 0) const Divider(indent: 80),
                          ContactTile(
                            contact: matchingContacts[i],
                            onTap: () =>
                                _openContactChat(matchingContacts[i].id),
                          ),
                        ],
                      ],
                    ],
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
