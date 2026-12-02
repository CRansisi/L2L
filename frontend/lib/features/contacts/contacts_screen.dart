import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../core/constants/app_strings.dart';
import '../../core/router/route_names.dart';
import '../../core/theme/app_text_styles.dart';
import '../../models/user_profile.dart';
import '../../providers/contacts_provider.dart';
import '../../providers/profile_provider.dart';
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

  Future<void> _requestAccess() async {
    PermissionStatus status;
    try {
      status = await Permission.contacts.request();
    } on PlatformException {
      if (mounted) {
        setState(() => _error = AppStrings.permissionError);
      }
      return;
    }
    if (!mounted) {
      return;
    }
    if (status.isGranted || status.isLimited) {
      final profile = ref.read(profileProvider) ?? const UserProfile();
      ref.read(profileProvider.notifier).updateProfile(
            UserProfile(
              name: profile.name,
              phone: profile.phone,
              photoPath: profile.photoPath,
              preferredLanguage: profile.preferredLanguage,
              contactsAccess: true,
            ),
          );
      setState(() => _error = null);
    } else {
      setState(() => _error = AppStrings.contactsDenied);
    }
  }

  @override
  Widget build(BuildContext context) {
    final contacts = ref.watch(contactsProvider);
    final profile = ref.watch(profileProvider);
    final hasAccess = profile?.contactsAccess ?? false;
    final visibleContacts = contacts
        .where((contact) => contact.name.toLowerCase().contains(_query.toLowerCase()))
        .toList();
    return Scaffold(
      appBar: AppBar(title: const Text(AppStrings.contacts)),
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
            child: !hasAccess
                ? EmptyState(
                    message: AppStrings.contactsDenied,
                    icon: Icons.contacts_outlined,
                    actionLabel: AppStrings.allowAccess,
                    onAction: _requestAccess,
                  )
                : visibleContacts.isEmpty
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
                            onTap: () => context.push(
                              RouteNames.chat.replaceFirst(
                                ':id',
                                Uri.encodeComponent(contact.id),
                              ),
                            ),
                          );
                        },
                      ),
          ),
        ],
      ),
    );
  }
}
