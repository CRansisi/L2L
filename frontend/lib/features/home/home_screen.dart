import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/constants/app_strings.dart';
import '../../core/router/route_names.dart';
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
      appBar: AppBar(
        title: const Text(AppStrings.home),
        actions: [
          IconButton(
            tooltip: AppStrings.settings,
            onPressed: () => context.push(RouteNames.settings),
            icon: const Icon(Icons.settings_outlined),
          ),
        ],
      ),
      body: Column(
        children: [
          SearchField(
            controller: _searchController,
            onChanged: (query) => setState(() => _query = query),
          ),
          const FilterChips(),
          Expanded(
            child: visibleChats.isEmpty
                ? EmptyState(
                    message: _query.isEmpty && filter == ChatFilter.all
                        ? AppStrings.noChats
                        : AppStrings.noResults,
                    icon: Icons.chat_bubble_outline,
                  )
                : ListView.builder(
                    itemCount: visibleChats.length,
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
        child: const Icon(Icons.person_add_alt_1),
      ),
    );
  }
}
