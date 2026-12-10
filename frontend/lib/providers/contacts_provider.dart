import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/utils/device_contacts_service.dart';
import '../models/contact.dart';
import 'backend_providers.dart';

final contactsPermissionProvider = StateProvider<DeviceContactsPermission>(
  (ref) => DeviceContactsService.isSupported
      ? DeviceContactsPermission.denied
      : DeviceContactsPermission.unsupported,
);

/// On Android/iOS: reads the device owner's phone book (with READ_CONTACTS
/// permission), matches phone numbers against L2L users via
/// `match_contacts_by_phone`, and merges explicitly saved contacts.
///
/// On Web/Desktop (where no native phone book exists): returns ONLY contacts
/// the user explicitly saved via phone number plus the designated Demo Contact
/// (`list_saved_contacts(p_include_demo: true)`) — never all registered users.
class ContactsNotifier extends Notifier<List<Contact>> {
  @override
  List<Contact> build() {
    final userId = ref.watch(sessionUserIdProvider).valueOrNull;
    if (userId == null || ref.watch(repositoryProvider) == null) {
      return const [];
    }
    Future.microtask(refresh);
    return const [];
  }

  Future<void> refresh() async {
    final repo = ref.read(repositoryProvider);
    if (repo == null || !repo.isSignedIn) {
      return;
    }
    try {
      if (DeviceContactsService.isSupported) {
        final deviceResult = await DeviceContactsService.instance
            .readDeviceContacts(requestPermission: true);
        ref.read(contactsPermissionProvider.notifier).state =
            deviceResult.permission;
        if (deviceResult.permission != DeviceContactsPermission.granted) {
          state = await repo.listSavedContacts(includeDemo: false);
          return;
        }
        state = await repo.matchDeviceContacts(deviceResult.phoneToSavedName);
      } else {
        ref.read(contactsPermissionProvider.notifier).state =
            DeviceContactsPermission.unsupported;
        state = await repo.listSavedContacts(includeDemo: kIsWeb);
      }
    } catch (_) {
      // keep previous list
    }
  }
}

final contactsProvider =
    NotifierProvider<ContactsNotifier, List<Contact>>(ContactsNotifier.new);
