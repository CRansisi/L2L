import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../core/constants/app_strings.dart';
import '../../core/router/route_names.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_text_styles.dart';
import '../../core/utils/device_contacts_service.dart';
import '../../data/l2l_repository.dart';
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
    final existing = ref
        .read(chatsProvider)
        .where((c) => !c.isGroup && c.otherUserId == contactId)
        .firstOrNull;
    if (existing != null) {
      if (mounted) {
        context.push(RouteNames.chat.replaceFirst(
          ':id',
          Uri.encodeComponent(existing.id),
        ));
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

  Future<void> _openJoinViaLinkDialog() async {
    final controller = TextEditingController();
    final raw = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text(AppStrings.joinGroupViaLink),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(
            hintText: AppStrings.pasteInviteLinkHint,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text(AppStrings.cancel),
          ),
          FilledButton(
            style: FilledButton.styleFrom(minimumSize: const Size(64, 40)),
            onPressed: () => Navigator.pop(dialogContext, controller.text),
            child: const Text(AppStrings.openInvite),
          ),
        ],
      ),
    );
    controller.dispose();
    if (raw == null || !mounted) {
      return;
    }
    final token = L2LRepository.extractInviteToken(raw);
    if (token == null || token.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text(AppStrings.inviteInvalidOrExpired)),
      );
      return;
    }
    context.push(
      RouteNames.joinGroup.replaceFirst(':token', Uri.encodeComponent(token)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final contacts = ref.watch(contactsProvider);
    final permission = ref.watch(contactsPermissionProvider);
    final needsPermission =
        permission == DeviceContactsPermission.denied ||
            permission == DeviceContactsPermission.permanentlyDenied;
    final visibleContacts = contacts
        .where((contact) => contact.name.toLowerCase().contains(_query.toLowerCase()))
        .toList();
    return Scaffold(
      backgroundColor: AppColors.mainSurface,
      appBar: AppBar(
        title: const Text(AppStrings.contacts),
        actions: [
          IconButton(
            tooltip: 'Sync contacts',
            onPressed: () => ref.read(contactsProvider.notifier).refresh(),
            icon: const Icon(Icons.refresh),
          ),
          IconButton(
            tooltip: AppStrings.joinGroupViaLink,
            onPressed: _openJoinViaLinkDialog,
            icon: const Icon(Icons.link),
          ),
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
            child: needsPermission
                ? EmptyState(
                    message: AppStrings.contactsDenied,
                    icon: Icons.contacts_outlined,
                    actionLabel:
                        permission == DeviceContactsPermission.permanentlyDenied
                            ? AppStrings.openSettings
                            : AppStrings.allowAccess,
                    onAction: () async {
                      if (permission ==
                          DeviceContactsPermission.permanentlyDenied) {
                        await openAppSettings();
                      }
                      await ref.read(contactsProvider.notifier).refresh();
                    },
                  )
                : visibleContacts.isEmpty
                    ? EmptyState(
                        message: _query.isEmpty
                            ? AppStrings.noContacts
                            : AppStrings.noResults,
                        icon: Icons.people_outline,
                      )
                    : RefreshIndicator(
                        onRefresh: () =>
                            ref.read(contactsProvider.notifier).refresh(),
                        child: ListView.builder(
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
          ),
        ],
      ),
    );
  }
}
