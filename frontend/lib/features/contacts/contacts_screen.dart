import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/constants/app_strings.dart';
import '../../core/router/route_names.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_text_styles.dart';
import '../../providers/contacts_provider.dart';
import '../../providers/backend_providers.dart';
import '../../providers/chats_provider.dart';
import '../../shared/widgets/empty_state.dart';
import '../home/search_field.dart';
import 'contact_tile.dart';

class ContactsScreen extends ConsumerStatefulWidget {
  const ContactsScreen({super.key});

  @override
  ConsumerState<ContactsScreen> createState() => _ContactsScreenState();
}

class _ContactsScreenState extends ConsumerState<ContactsScreen> {
  final _searchController = TextEditingController();
  String _query = '';
  String? _error;

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _openChat(String contactId) async {
    final repo = ref.read(repositoryProvider);
    if (repo == null) {
      return;
    }
    try {
      final conversationId = await repo.createDirect(contactId);
      await ref.read(chatsProvider.notifier).refresh();
      if (mounted) {
        context.push(RouteNames.chat.replaceFirst(
          ':id',
          Uri.encodeComponent(conversationId),
        ));
      }
    } catch (_) {
      if (mounted) {
        setState(() => _error = AppStrings.actionFailed);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final contacts = ref.watch(contactsProvider);
    // Users are discovered through L2L accounts on the backend, so device
    // contacts permission is not required to list them.
    final visibleContacts = contacts
        .where((contact) => contact.name.toLowerCase().contains(_query.toLowerCase()))
        .toList();
    return Scaffold(
      backgroundColor: AppColors.mainSurface,
      appBar: AppBar(
        title: const Text(AppStrings.contacts),
        actions: [
          IconButton(
            tooltip: AppStrings.newGroup,
            onPressed: () => context.push(RouteNames.createGroup),
            icon: const Icon(Icons.group_add_outlined),
          ),
        ],
      ),
      body: Column(
        children: [
          SearchField(
            controller: _searchController,
            onChanged: (value) => setState(() => _query = value),
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.all(8),
              child: Text(
                _error!,
                style: AppTextStyles.errorText(context),
              ),
            ),
          Expanded(
            child: visibleContacts.isEmpty
                ? EmptyState(
                    message: _query.isEmpty
                        ? AppStrings.noContacts
                        : AppStrings.noResults,
                    icon: Icons.people_outline,
                  )
                : ListView.builder(
                    itemCount: visibleContacts.length,
                    itemBuilder: (context, index) {
                      final contact = visibleContacts[index];
                      return ContactTile(
                        contact: contact,
                        onTap: () => _openChat(contact.id),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
