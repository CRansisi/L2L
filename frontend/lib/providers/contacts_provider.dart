import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/contact.dart';
import 'backend_providers.dart';

/// Discoverable L2L users (server-side search_users RPC; respects privacy settings).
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
      state = await repo.searchUsers();
    } catch (_) {
      // keep previous list
    }
  }
}

final contactsProvider =
    NotifierProvider<ContactsNotifier, List<Contact>>(ContactsNotifier.new);
