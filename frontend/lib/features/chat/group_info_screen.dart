import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/constants/app_strings.dart';
import '../../core/router/route_names.dart';
import '../../core/theme/app_colors.dart';
import '../../data/l2l_repository.dart';
import '../../providers/backend_providers.dart';
import '../../providers/chats_provider.dart';
import '../../providers/contacts_provider.dart';
import '../../shared/widgets/app_avatar.dart';

/// Group administration: members list, add/remove members, promote/demote admins.
/// Authorization is enforced server-side (RPCs + RLS); the UI only hides actions.
class GroupInfoScreen extends ConsumerStatefulWidget {
  const GroupInfoScreen({required this.chatId, super.key});

  final String chatId;

  @override
  ConsumerState<GroupInfoScreen> createState() => _GroupInfoScreenState();
}

class _GroupInfoScreenState extends ConsumerState<GroupInfoScreen> {
  List<GroupMember> _members = const [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final repo = ref.read(repositoryProvider);
    if (repo == null) {
      return;
    }
    try {
      final members = await repo.groupMembers(widget.chatId);
      if (mounted) {
        setState(() {
          _members = members;
          _loading = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() => _loading = false);
      }
    }
  }

  Future<void> _run(Future<void> Function(L2LRepository repo) action) async {
    final repo = ref.read(repositoryProvider);
    if (repo == null) {
      return;
    }
    try {
      await action(repo);
      await _load();
      ref.invalidate(groupMembersProvider(widget.chatId));
      await ref.read(chatsProvider.notifier).refresh();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text(AppStrings.actionFailed)),
        );
      }
    }
  }

  Future<void> _addMembers() async {
    final existing = _members.map((m) => m.userId).toSet();
    final candidates = ref
        .read(contactsProvider)
        .where((c) => !existing.contains(c.id))
        .toList();
    final chosen = <String>{};
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setLocal) => AlertDialog(
          title: const Text(AppStrings.addMembers),
          content: SizedBox(
            width: 320,
            child: candidates.isEmpty
                ? const Text(AppStrings.noContacts)
                : ListView(
                    shrinkWrap: true,
                    children: [
                      for (final c in candidates)
                        CheckboxListTile(
                          value: chosen.contains(c.id),
                          title: Text(c.name),
                          onChanged: (v) => setLocal(() {
                            if (v ?? false) {
                              chosen.add(c.id);
                            } else {
                              chosen.remove(c.id);
                            }
                          }),
                        ),
                    ],
                  ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text(AppStrings.cancel),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text(AppStrings.confirm),
            ),
          ],
        ),
      ),
    );
    if ((confirmed ?? false) && chosen.isNotEmpty) {
      await _run((repo) => repo.groupAdd(widget.chatId, chosen.toList()));
    }
  }

  @override
  Widget build(BuildContext context) {
    final me = ref.watch(repositoryProvider)?.userId;
    final myRole = _members
        .where((m) => m.userId == me)
        .map((m) => m.role)
        .firstOrNull;
    final isAdmin = myRole == 'owner' || myRole == 'admin';
    return Scaffold(
      backgroundColor: AppColors.mainSurface,
      appBar: AppBar(title: const Text(AppStrings.groupInfo)),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              children: [
                if (isAdmin)
                  ListTile(
                    leading: const Icon(Icons.person_add_alt_1),
                    title: const Text(AppStrings.addMembers),
                    onTap: _addMembers,
                  ),
                for (final member in _members)
                  ListTile(
                    leading: AppAvatar(name: member.name),
                    title: Text(member.userId == me
                        ? '${member.name} (you)'
                        : member.name),
                    subtitle: Text(member.role),
                    trailing: member.userId == me || member.role == 'owner'
                        ? null
                        : (isAdmin
                            ? PopupMenuButton<String>(
                                onSelected: (value) => _run((repo) {
                                  if (value == 'remove') {
                                    return repo.groupRemove(
                                        widget.chatId, member.userId);
                                  }
                                  return repo.groupSetRole(
                                      widget.chatId, member.userId, value);
                                }),
                                itemBuilder: (context) => [
                                  if (myRole == 'owner')
                                    PopupMenuItem(
                                      value: member.role == 'admin'
                                          ? 'member'
                                          : 'admin',
                                      child: Text(member.role == 'admin'
                                          ? AppStrings.removeAdmin
                                          : AppStrings.makeAdmin),
                                    ),
                                  if (myRole == 'owner' ||
                                      member.role == 'member')
                                    const PopupMenuItem(
                                      value: 'remove',
                                      child: Text(AppStrings.removeMember),
                                    ),
                                ],
                              )
                            : null),
                  ),
                const Divider(),
                if (myRole != null && myRole != 'owner')
                  ListTile(
                    leading: const Icon(Icons.exit_to_app),
                    title: const Text(AppStrings.leaveGroup),
                    onTap: () async {
                      final repo = ref.read(repositoryProvider);
                      if (repo == null || me == null) {
                        return;
                      }
                      try {
                        await repo.groupRemove(widget.chatId, me);
                        await ref.read(chatsProvider.notifier).refresh();
                        if (context.mounted) {
                          context.go(RouteNames.home);
                        }
                      } catch (_) {
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                                content: Text(AppStrings.actionFailed)),
                          );
                        }
                      }
                    },
                  ),
              ],
            ),
    );
  }
}
