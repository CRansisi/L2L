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

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final chats = ref.watch(chatsProvider);
    final filter = ref.watch(filterProvider);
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

    return Scaffold(
      backgroundColor: AppColors.mainSurface,
      appBar: AppBar(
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
                ? EmptyState(
                    message: _query.isEmpty && filter == ChatFilter.all
                        ? AppStrings.noChats
                        : AppStrings.noResults,
                    icon: Icons.chat_bubble_outline,
                  )
                : ListView.separated(
                    itemCount: visibleChats.length,
                    separatorBuilder: (_, _) => const Divider(indent: 80),
                    itemBuilder: (context, index) => ChatListTile(
                      chat: visibleChats[index],
                      onTap: () => context.push(
                        RouteNames.chat.replaceFirst(
                          ':id',
                          Uri.encodeComponent(visibleChats[index].id),
                        ),
                      ),
                    ),
                  ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton(
        tooltip: AppStrings.contacts,
        onPressed: () => context.push(RouteNames.contacts),
        child: const Icon(Icons.add_comment_outlined, size: 26),
      ),
    );
  }
}
