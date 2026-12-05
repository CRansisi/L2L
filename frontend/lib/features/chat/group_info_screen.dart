import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/constants/app_languages.dart';
import '../../core/constants/app_strings.dart';
import '../../core/router/route_names.dart';
import '../../core/theme/app_colors.dart';
import '../../data/l2l_repository.dart';
import '../../models/contact.dart';
import '../../providers/backend_providers.dart';
import '../../providers/chats_provider.dart';
import '../../providers/contacts_provider.dart';
import '../../shared/widgets/app_avatar.dart';
import '../../shared/widgets/empty_state.dart';

/// Group administration: group header, member search/profiles, add/remove
/// members, promote/demote admins, clear chat history, and exit group.
/// Authorization is enforced server-side (RPCs + RLS); the UI reflects roles.
class GroupInfoScreen extends ConsumerStatefulWidget {
  const GroupInfoScreen({required this.chatId, super.key});

  final String chatId;

  @override
  ConsumerState<GroupInfoScreen> createState() => _GroupInfoScreenState();
}

class _GroupInfoScreenState extends ConsumerState<GroupInfoScreen> {
  final _memberSearchController = TextEditingController();
  List<GroupMember> _members = const [];
  ConversationDetails? _details;
  String _memberQuery = '';
  bool _loading = true;
  bool _busy = false;
  String? _loadError;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _memberSearchController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final repo = ref.read(repositoryProvider);
    if (repo == null) {
      if (mounted) {
        setState(() => _loading = false);
      }
      return;
    }
    if (mounted) {
      setState(() {
        _loading = _members.isEmpty;
        _loadError = null;
      });
    }
    try {
      final members = await repo.groupMembers(widget.chatId);
      ConversationDetails? details = _details;
      try {
        details = await repo.conversationDetails(widget.chatId);
      } catch (_) {
        // Fall back to chatsProvider metadata if conversationDetails fails.
      }
      if (!mounted) {
        return;
      }
      setState(() {
        _members = members;
        _details = details;
        _loading = false;
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          _loading = false;
          _loadError = AppStrings.actionFailed;
        });
      }
    }
  }

  String _errorMessage(Object error) {
    if (error is PostgrestException) {
      final text = '${error.code ?? ''} ${error.message}'.toLowerCase();
      if (error.code == 'PGRST202' ||
          error.code == '42883' ||
          text.contains('clear_conversation_history') ||
          text.contains('transfer_group_ownership') ||
          text.contains('get_or_create_group_invite') ||
          text.contains('revoke_group_invite')) {
        return AppStrings.migrationNeeded;
      }
    }
    return AppStrings.actionFailed;
  }

  void _showSnack(String message) {
    if (!mounted) {
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  Future<bool> _run(Future<void> Function(L2LRepository repo) action) async {
    final repo = ref.read(repositoryProvider);
    if (repo == null || _busy) {
      return false;
    }
    setState(() => _busy = true);
    try {
      await action(repo);
      await _load();
      ref.invalidate(groupMembersProvider(widget.chatId));
      await ref.read(chatsProvider.notifier).refresh();
      return true;
    } catch (error) {
      _showSnack(_errorMessage(error));
      return false;
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  String _roleLabel(String role) {
    switch (role) {
      case 'owner':
        return AppStrings.roleOwner;
      case 'admin':
        return AppStrings.roleAdmin;
      default:
        return AppStrings.roleMember;
    }
  }

  int _roleRank(String role) {
    switch (role) {
      case 'owner':
        return 0;
      case 'admin':
        return 1;
      default:
        return 2;
    }
  }

  List<GroupMember> _sortedFilteredMembers() {
    final query = _memberQuery.trim().toLowerCase();
    final filtered = _members.where((m) {
      if (query.isEmpty) {
        return true;
      }
      final role = _roleLabel(m.role).toLowerCase();
      return m.name.toLowerCase().contains(query) || role.contains(query);
    }).toList();
    filtered.sort((a, b) {
      final rankCmp = _roleRank(a.role).compareTo(_roleRank(b.role));
      if (rankCmp != 0) {
        return rankCmp;
      }
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
    return filtered;
  }

  Future<void> _editGroupDetails(String currentName, String? currentDesc) async {
    final nameController = TextEditingController(text: currentName);
    final descController = TextEditingController(text: currentDesc ?? '');
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text(AppStrings.editGroup),
        content: SizedBox(
          width: 360,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameController,
                maxLength: 80,
                decoration: const InputDecoration(
                  labelText: AppStrings.groupName,
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: descController,
                maxLines: 3,
                maxLength: 240,
                decoration: const InputDecoration(
                  labelText: AppStrings.groupDescription,
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text(AppStrings.cancel),
          ),
          FilledButton(
            style: FilledButton.styleFrom(minimumSize: const Size(64, 40)),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text(AppStrings.save),
          ),
        ],
      ),
    );
    final nextName = nameController.text.trim();
    final nextDesc = descController.text.trim();
    nameController.dispose();
    descController.dispose();
    if ((confirmed ?? false) && nextName.isNotEmpty) {
      await _run(
        (repo) => repo.updateGroup(
          conversationId: widget.chatId,
          name: nextName,
          description: nextDesc,
        ),
      );
    }
  }

  Future<void> _addMembers() async {
    final existingIds = _members.map((m) => m.userId).toSet();
    final contacts = ref.read(contactsProvider);
    if (contacts.isEmpty) {
      await ref.read(contactsProvider.notifier).refresh();
    }
    if (!mounted) {
      return;
    }
    final chosenIds = await showDialog<List<String>>(
      context: context,
      builder: (context) => _AddMembersDialog(
        contacts: ref.read(contactsProvider),
        existingMemberIds: existingIds,
      ),
    );
    if (chosenIds != null && chosenIds.isNotEmpty) {
      await _run((repo) => repo.groupAdd(widget.chatId, chosenIds));
    }
  }

  Future<void> _confirmRemoveMember(GroupMember member) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text(AppStrings.removeMember),
        content: Text(
          AppStrings.removeMemberConfirm.replaceFirst('{name}', member.name),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text(AppStrings.cancel),
          ),
          FilledButton(
            style: FilledButton.styleFrom(minimumSize: const Size(64, 40)),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text(AppStrings.removeMember),
          ),
        ],
      ),
    );
    if (confirmed ?? false) {
      await _run((repo) => repo.groupRemove(widget.chatId, member.userId));
    }
  }

  Future<void> _openDirectChat(String otherUserId) async {
    final repo = ref.read(repositoryProvider);
    if (repo == null || _busy) {
      return;
    }
    setState(() => _busy = true);
    try {
      final conversationId = await repo.createDirect(otherUserId);
      await ref.read(chatsProvider.notifier).refresh();
      if (mounted) {
        context.push(
          RouteNames.chat.replaceFirst(':id', Uri.encodeComponent(conversationId)),
        );
      }
    } catch (error) {
      _showSnack(_errorMessage(error));
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  void _showMemberProfile(
    GroupMember member, {
    required String? me,
    required String? myRole,
  }) {
    final isMe = member.userId == me;
    final canPromote = myRole == 'owner' && !isMe && member.role != 'owner';
    final canRemove = !isMe &&
        member.role != 'owner' &&
        (myRole == 'owner' || (myRole == 'admin' && member.role == 'member'));
    final languageName =
        AppLanguages.byCode(member.preferredLanguage)?.nativeName;

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              AppAvatar(
                name: member.name,
                photoPath: member.avatarUrl,
                radius: 36,
              ),
              const SizedBox(height: 12),
              Text(
                isMe ? '${member.name} (${AppStrings.you})' : member.name,
                style: Theme.of(sheetContext).textTheme.titleLarge,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                alignment: WrapAlignment.center,
                children: [
                  _RoleChip(
                    label: _roleLabel(member.role),
                    highlighted: member.role != 'member',
                  ),
                  if (languageName != null)
                    Chip(
                      label: Text(languageName),
                      visualDensity: VisualDensity.compact,
                    ),
                ],
              ),
              const SizedBox(height: 12),
              if (!isMe)
                ListTile(
                  leading: const Icon(Icons.chat_outlined),
                  title: const Text(AppStrings.messageMember),
                  onTap: () {
                    Navigator.pop(sheetContext);
                    _openDirectChat(member.userId);
                  },
                ),
              if (canPromote)
                ListTile(
                  leading: Icon(
                    member.role == 'admin'
                        ? Icons.remove_moderator_outlined
                        : Icons.admin_panel_settings_outlined,
                  ),
                  title: Text(
                    member.role == 'admin'
                        ? AppStrings.removeAdmin
                        : AppStrings.makeAdmin,
                  ),
                  onTap: () {
                    Navigator.pop(sheetContext);
                    _run(
                      (repo) => repo.groupSetRole(
                        widget.chatId,
                        member.userId,
                        member.role == 'admin' ? 'member' : 'admin',
                      ),
                    );
                  },
                ),
              if (canRemove)
                ListTile(
                  leading: Icon(
                    Icons.person_remove_outlined,
                    color: Theme.of(sheetContext).colorScheme.error,
                  ),
                  title: Text(
                    AppStrings.removeMember,
                    style: TextStyle(
                      color: Theme.of(sheetContext).colorScheme.error,
                    ),
                  ),
                  onTap: () {
                    Navigator.pop(sheetContext);
                    _confirmRemoveMember(member);
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _clearChat() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text(AppStrings.clearChat),
        content: const Text(AppStrings.clearChatConfirm),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text(AppStrings.cancel),
          ),
          FilledButton(
            style: FilledButton.styleFrom(minimumSize: const Size(64, 40)),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text(AppStrings.clearChat),
          ),
        ],
      ),
    );
    if (!(confirmed ?? false) || _busy) {
      return;
    }
    setState(() => _busy = true);
    try {
      await ref.read(chatsProvider.notifier).clearChatHistory(widget.chatId);
      _showSnack(AppStrings.chatCleared);
    } catch (error) {
      _showSnack(_errorMessage(error));
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _exitGroup(String? me, String? myRole) async {
    final repo = ref.read(repositoryProvider);
    if (repo == null || me == null || myRole == null || _busy) {
      return;
    }

    if (myRole == 'owner') {
      final candidates = _members.where((m) => m.userId != me).toList();
      if (candidates.isEmpty) {
        await showDialog<void>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            title: const Text(AppStrings.ownerExitTitle),
            content: const Text(AppStrings.ownerSoleMemberNotice),
            actions: [
              FilledButton(
                style: FilledButton.styleFrom(minimumSize: const Size(64, 40)),
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text(AppStrings.confirm),
              ),
            ],
          ),
        );
        return;
      }

      String? selectedOwnerId = candidates.first.userId;
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => StatefulBuilder(
          builder: (context, setLocal) => AlertDialog(
            title: const Text(AppStrings.ownerExitTitle),
            content: SizedBox(
              width: 380,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(AppStrings.ownerExitPrompt),
                  const SizedBox(height: 12),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 260),
                    child: ListView.builder(
                      shrinkWrap: true,
                      itemCount: candidates.length,
                      itemBuilder: (context, index) {
                        final candidate = candidates[index];
                        final isSelected = selectedOwnerId == candidate.userId;
                        return ListTile(
                          leading: AppAvatar(
                            name: candidate.name,
                            photoPath: candidate.avatarUrl,
                            radius: 18,
                          ),
                          title: Text(candidate.name),
                          subtitle: Text(_roleLabel(candidate.role)),
                          trailing: Icon(
                            isSelected
                                ? Icons.radio_button_checked
                                : Icons.radio_button_off,
                          ),
                          onTap: () =>
                              setLocal(() => selectedOwnerId = candidate.userId),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext, false),
                child: const Text(AppStrings.cancel),
              ),
              FilledButton(
                style: FilledButton.styleFrom(minimumSize: const Size(64, 40)),
                onPressed: selectedOwnerId == null
                    ? null
                    : () => Navigator.pop(dialogContext, true),
                child: const Text(AppStrings.transferAndExit),
              ),
            ],
          ),
        ),
      );
      if (!(confirmed ?? false) || selectedOwnerId == null) {
        return;
      }
      setState(() => _busy = true);
      try {
        await repo.transferGroupOwnership(widget.chatId, selectedOwnerId!);
        await repo.groupRemove(widget.chatId, me);
        ref.invalidate(groupMembersProvider(widget.chatId));
        ref.invalidate(messagesProvider(widget.chatId));
        await ref.read(chatsProvider.notifier).refresh();
        if (mounted) {
          context.go(RouteNames.home);
        }
      } catch (error) {
        _showSnack(_errorMessage(error));
      } finally {
        if (mounted) {
          setState(() => _busy = false);
        }
      }
      return;
    }

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text(AppStrings.exitGroup),
        content: const Text(AppStrings.exitGroupConfirm),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text(AppStrings.cancel),
          ),
          FilledButton(
            style: FilledButton.styleFrom(minimumSize: const Size(64, 40)),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text(AppStrings.exitGroup),
          ),
        ],
      ),
    );
    if (!(confirmed ?? false)) {
      return;
    }

    setState(() => _busy = true);
    try {
      await repo.groupRemove(widget.chatId, me);
      ref.invalidate(groupMembersProvider(widget.chatId));
      ref.invalidate(messagesProvider(widget.chatId));
      await ref.read(chatsProvider.notifier).refresh();
      if (mounted) {
        context.go(RouteNames.home);
      }
    } catch (error) {
      _showSnack(_errorMessage(error));
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _openInviteLinkSheet(
    String groupName,
    String? groupAvatar,
  ) async {
    final repo = ref.read(repositoryProvider);
    if (repo == null) {
      return;
    }
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) => _GroupInviteLinkSheet(
        conversationId: widget.chatId,
        groupName: groupName,
        groupAvatar: groupAvatar,
        repo: repo,
        errorMapper: _errorMessage,
        onMessage: _showSnack,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final repo = ref.watch(repositoryProvider);
    final me = repo?.userId;
    final chats = ref.watch(chatsProvider);
    final chat = chats.where((c) => c.id == widget.chatId).firstOrNull;
    final groupName = _details?.name.isNotEmpty == true
        ? _details!.name
        : (chat?.name ?? AppStrings.groupInfo);
    final groupDescription = _details?.description;
    final groupAvatar = _details?.avatarUrl ?? chat?.photoPath;

    final myRole = _members
        .where((m) => m.userId == me)
        .map((m) => m.role)
        .firstOrNull;
    final isAdmin = myRole == 'owner' || myRole == 'admin';
    final visibleMembers = _sortedFilteredMembers();
    final colorScheme = Theme.of(context).colorScheme;

    return Scaffold(
      backgroundColor: AppColors.mainSurface,
      appBar: AppBar(
        title: const Text(AppStrings.groupInfo),
        actions: [
          if (isAdmin && !_loading)
            IconButton(
              tooltip: AppStrings.editGroup,
              onPressed: _busy
                  ? null
                  : () => _editGroupDetails(groupName, groupDescription),
              icon: const Icon(Icons.edit_outlined),
            ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : (_loadError != null && _members.isEmpty)
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        EmptyState(
                          message: _loadError!,
                          icon: Icons.error_outline,
                        ),
                        const SizedBox(height: 12),
                        FilledButton(
                          style: FilledButton.styleFrom(
                            minimumSize: const Size(120, 44),
                          ),
                          onPressed: _load,
                          child: const Text(AppStrings.retry),
                        ),
                      ],
                    ),
                  ),
                )
              : Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 720),
                    child: ListView(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      children: [
                        if (_busy) const LinearProgressIndicator(),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                          child: Card(
                            child: Padding(
                              padding: const EdgeInsets.all(20),
                              child: Column(
                                children: [
                                  AppAvatar(
                                    name: groupName,
                                    photoPath: groupAvatar,
                                    radius: 40,
                                    isGroup: true,
                                  ),
                                  const SizedBox(height: 12),
                                  Text(
                                    groupName,
                                    style: Theme.of(context)
                                        .textTheme
                                        .headlineSmall,
                                    textAlign: TextAlign.center,
                                  ),
                                  if (groupDescription != null &&
                                      groupDescription.trim().isNotEmpty) ...[
                                    const SizedBox(height: 6),
                                    Text(
                                      groupDescription.trim(),
                                      style: Theme.of(context)
                                          .textTheme
                                          .bodyMedium,
                                      textAlign: TextAlign.center,
                                    ),
                                  ],
                                  const SizedBox(height: 6),
                                  Text(
                                    '${_members.length} ${_members.length == 1 ? 'member' : 'members'}',
                                    style: Theme.of(context)
                                        .textTheme
                                        .bodySmall
                                        ?.copyWith(
                                          color: colorScheme.onSurfaceVariant,
                                        ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                        if (myRole == null && me != null)
                          Padding(
                            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                            child: Card(
                              color: colorScheme.surfaceContainerHighest,
                              child: const Padding(
                                padding: EdgeInsets.all(12),
                                child: Row(
                                  children: [
                                    Icon(Icons.info_outline),
                                    SizedBox(width: 12),
                                    Expanded(
                                      child: Text(AppStrings.leftGroupNotice),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  '${AppStrings.membersHeading} (${_members.length})',
                                  style: Theme.of(context)
                                      .textTheme
                                      .titleMedium,
                                ),
                              ),
                              if (isAdmin)
                                FilledButton.tonalIcon(
                                  style: FilledButton.styleFrom(
                                    minimumSize: const Size(0, 40),
                                  ),
                                  onPressed: _busy ? null : _addMembers,
                                  icon: const Icon(Icons.person_add_alt_1),
                                  label: const Text(AppStrings.addMembers),
                                ),
                            ],
                          ),
                        ),
                        if (isAdmin)
                          Padding(
                            padding: const EdgeInsets.fromLTRB(16, 10, 16, 2),
                            child: Card(
                              margin: EdgeInsets.zero,
                              child: ListTile(
                                leading: CircleAvatar(
                                  backgroundColor: AppColors.secondarySurface,
                                  foregroundColor: AppColors.primary,
                                  child: const Icon(Icons.link),
                                ),
                                title: const Text(AppStrings.inviteViaLink),
                                subtitle: const Text(
                                  AppStrings.inviteViaLinkSubtitle,
                                ),
                                trailing: const Icon(Icons.chevron_right),
                                onTap: _busy
                                    ? null
                                    : () => _openInviteLinkSheet(
                                          groupName,
                                          groupAvatar,
                                        ),
                              ),
                            ),
                          ),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
                          child: TextField(
                            controller: _memberSearchController,
                            onChanged: (value) =>
                                setState(() => _memberQuery = value),
                            decoration: InputDecoration(
                              hintText: AppStrings.searchMembers,
                              prefixIcon: const Icon(Icons.search),
                              isDense: true,
                              suffixIcon: _memberQuery.isEmpty
                                  ? null
                                  : IconButton(
                                      tooltip: AppStrings.clearSearch,
                                      onPressed: () {
                                        _memberSearchController.clear();
                                        setState(() => _memberQuery = '');
                                      },
                                      icon: const Icon(Icons.close),
                                    ),
                            ),
                          ),
                        ),
                        if (visibleMembers.isEmpty)
                          const Padding(
                            padding: EdgeInsets.symmetric(vertical: 24),
                            child: EmptyState(
                              message: AppStrings.noMatchingMembers,
                              icon: Icons.search_off,
                            ),
                          )
                        else
                          for (final member in visibleMembers)
                            _buildMemberTile(
                              context,
                              member: member,
                              me: me,
                              myRole: myRole,
                              isAdmin: isAdmin,
                            ),
                        const Divider(height: 24),
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 4,
                          ),
                          child: Text(
                            AppStrings.groupActions,
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                        ),
                        ListTile(
                          leading: Icon(
                            Icons.cleaning_services_outlined,
                            color: colorScheme.error,
                          ),
                          title: Text(
                            AppStrings.clearChat,
                            style: TextStyle(color: colorScheme.error),
                          ),
                          onTap: _busy ? null : _clearChat,
                        ),
                        if (myRole != null)
                          ListTile(
                            leading: Icon(
                              Icons.exit_to_app,
                              color: colorScheme.error,
                            ),
                            title: Text(
                              AppStrings.exitGroup,
                              style: TextStyle(color: colorScheme.error),
                            ),
                            onTap: _busy ? null : () => _exitGroup(me, myRole),
                          ),
                      ],
                    ),
                  ),
                ),
    );
  }

  Widget _buildMemberTile(
    BuildContext context, {
    required GroupMember member,
    required String? me,
    required String? myRole,
    required bool isAdmin,
  }) {
    final isMe = member.userId == me;
    final canPromote = myRole == 'owner' && !isMe && member.role != 'owner';
    final canRemove = !isMe &&
        member.role != 'owner' &&
        (myRole == 'owner' || (myRole == 'admin' && member.role == 'member'));
    final languageName =
        AppLanguages.byCode(member.preferredLanguage)?.nativeName;

    return ListTile(
      leading: AppAvatar(name: member.name, photoPath: member.avatarUrl),
      title: Row(
        children: [
          Flexible(
            child: Text(
              isMe ? '${member.name} (${AppStrings.you})' : member.name,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const SizedBox(width: 8),
          _RoleChip(
            label: _roleLabel(member.role),
            highlighted: member.role != 'member',
          ),
        ],
      ),
      subtitle: languageName == null ? null : Text(languageName),
      onTap: () => _showMemberProfile(member, me: me, myRole: myRole),
      trailing: (!isAdmin || (!canPromote && !canRemove))
          ? null
          : PopupMenuButton<String>(
              onSelected: (value) {
                if (value == 'remove') {
                  _confirmRemoveMember(member);
                } else {
                  _run(
                    (repo) =>
                        repo.groupSetRole(widget.chatId, member.userId, value),
                  );
                }
              },
              itemBuilder: (context) => [
                if (canPromote)
                  PopupMenuItem(
                    value: member.role == 'admin' ? 'member' : 'admin',
                    child: Text(
                      member.role == 'admin'
                          ? AppStrings.removeAdmin
                          : AppStrings.makeAdmin,
                    ),
                  ),
                if (canRemove)
                  const PopupMenuItem(
                    value: 'remove',
                    child: Text(AppStrings.removeMember),
                  ),
              ],
            ),
    );
  }
}

class _RoleChip extends StatelessWidget {
  const _RoleChip({required this.label, required this.highlighted});

  final String label;
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: highlighted
            ? colorScheme.primaryContainer
            : colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        label,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: highlighted
                  ? colorScheme.onPrimaryContainer
                  : colorScheme.onSurfaceVariant,
            ),
      ),
    );
  }
}

class _AddMembersDialog extends StatefulWidget {
  const _AddMembersDialog({
    required this.contacts,
    required this.existingMemberIds,
  });

  final List<Contact> contacts;
  final Set<String> existingMemberIds;

  @override
  State<_AddMembersDialog> createState() => _AddMembersDialogState();
}

class _AddMembersDialogState extends State<_AddMembersDialog> {
  final _searchController = TextEditingController();
  final Set<String> _chosen = {};
  String _query = '';

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final candidates = widget.contacts
        .where((c) => !widget.existingMemberIds.contains(c.id))
        .toList();
    final q = _query.trim().toLowerCase();
    final filtered = q.isEmpty
        ? candidates
        : candidates
            .where((c) => c.name.toLowerCase().contains(q))
            .toList();
    final selectedContacts =
        candidates.where((c) => _chosen.contains(c.id)).toList();

    return AlertDialog(
      title: const Text(AppStrings.addMembers),
      content: SizedBox(
        width: 420,
        height: 440,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              controller: _searchController,
              onChanged: (value) => setState(() => _query = value),
              decoration: InputDecoration(
                hintText: AppStrings.searchContacts,
                prefixIcon: const Icon(Icons.search),
                isDense: true,
                suffixIcon: _query.isEmpty
                    ? null
                    : IconButton(
                        tooltip: AppStrings.clearSearch,
                        onPressed: () {
                          _searchController.clear();
                          setState(() => _query = '');
                        },
                        icon: const Icon(Icons.close),
                      ),
              ),
            ),
            if (selectedContacts.isNotEmpty) ...[
              const SizedBox(height: 10),
              Text(
                AppStrings.selectedCount
                    .replaceFirst('{count}', '${selectedContacts.length}'),
                style: Theme.of(context).textTheme.labelMedium,
              ),
              const SizedBox(height: 6),
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 96),
                child: SingleChildScrollView(
                  child: Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final c in selectedContacts)
                        InputChip(
                          avatar: AppAvatar(
                            name: c.name,
                            photoPath: c.photoPath,
                            radius: 12,
                          ),
                          label: Text(c.name),
                          onDeleted: () => setState(() => _chosen.remove(c.id)),
                        ),
                    ],
                  ),
                ),
              ),
            ],
            const SizedBox(height: 8),
            Expanded(
              child: candidates.isEmpty
                  ? EmptyState(
                      message: widget.contacts.isEmpty
                          ? AppStrings.noContacts
                          : AppStrings.allContactsInGroup,
                      icon: Icons.people_outline,
                    )
                  : filtered.isEmpty
                      ? const EmptyState(
                          message: AppStrings.noResults,
                          icon: Icons.search_off,
                        )
                      : ListView.builder(
                          itemCount: filtered.length,
                          itemBuilder: (context, index) {
                            final c = filtered[index];
                            final selected = _chosen.contains(c.id);
                            return CheckboxListTile(
                              value: selected,
                              secondary: AppAvatar(
                                name: c.name,
                                photoPath: c.photoPath,
                                radius: 18,
                              ),
                              title: Text(c.name),
                              onChanged: (v) => setState(() {
                                if (v ?? false) {
                                  _chosen.add(c.id);
                                } else {
                                  _chosen.remove(c.id);
                                }
                              }),
                            );
                          },
                        ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text(AppStrings.cancel),
        ),
        FilledButton(
          style: FilledButton.styleFrom(minimumSize: const Size(64, 40)),
          onPressed: _chosen.isEmpty
              ? null
              : () => Navigator.pop(context, _chosen.toList()),
          child: Text(
            _chosen.isEmpty
                ? AppStrings.confirm
                : '${AppStrings.confirm} (${_chosen.length})',
          ),
        ),
      ],
    );
  }
}

class _GroupInviteLinkSheet extends StatefulWidget {
  const _GroupInviteLinkSheet({
    required this.conversationId,
    required this.groupName,
    required this.groupAvatar,
    required this.repo,
    required this.errorMapper,
    required this.onMessage,
  });

  final String conversationId;
  final String groupName;
  final String? groupAvatar;
  final L2LRepository repo;
  final String Function(Object error) errorMapper;
  final void Function(String message) onMessage;

  @override
  State<_GroupInviteLinkSheet> createState() => _GroupInviteLinkSheetState();
}

class _GroupInviteLinkSheetState extends State<_GroupInviteLinkSheet> {
  GroupInviteLink? _invite;
  bool _loading = true;
  bool _busy = false;
  bool _revoked = false;
  String? _error;
  String? _statusMessage;

  @override
  void initState() {
    super.initState();
    _loadInvite();
  }

  Future<void> _loadInvite({bool reset = false}) async {
    setState(() {
      _loading = _invite == null;
      _busy = _invite != null;
      _error = null;
      _revoked = false;
      _statusMessage = null;
    });
    try {
      final link = await widget.repo.getOrCreateGroupInvite(
        widget.conversationId,
        reset: reset,
      );
      if (!mounted) {
        return;
      }
      setState(() {
        _invite = link;
        _loading = false;
        _busy = false;
      });
    } catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _loading = false;
        _busy = false;
        _error = widget.errorMapper(error);
      });
    }
  }

  Future<void> _copyLink(String url) async {
    await Clipboard.setData(ClipboardData(text: url));
    if (mounted) {
      setState(() => _statusMessage = AppStrings.inviteLinkCopied);
      widget.onMessage(AppStrings.inviteLinkCopied);
    }
  }

  Future<void> _shareLink(String url) async {
    final shareText = 'Join "${widget.groupName}" on Link2Lanka: $url';
    final sentCount = await showModalBottomSheet<int>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _ShareInviteToChatSheet(
        currentConversationId: widget.conversationId,
        shareText: shareText,
        repo: widget.repo,
        errorMapper: widget.errorMapper,
      ),
    );
    if (!mounted || sentCount == null || sentCount <= 0) return;
    final msg = sentCount == 1
        ? 'Invite link sent to 1 chat'
        : 'Invite link sent to $sentCount chats';
    setState(() => _statusMessage = msg);
    widget.onMessage(msg);
  }

  Future<void> _confirmReset() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text(AppStrings.resetLink),
        content: const Text(AppStrings.resetLinkConfirm),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text(AppStrings.cancel),
          ),
          FilledButton(
            style: FilledButton.styleFrom(minimumSize: const Size(64, 40)),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text(AppStrings.resetLink),
          ),
        ],
      ),
    );
    if (confirmed ?? false) {
      await _loadInvite(reset: true);
    }
  }

  Future<void> _confirmRevoke() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text(AppStrings.revokeLink),
        content: const Text(AppStrings.revokeLinkConfirm),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text(AppStrings.cancel),
          ),
          FilledButton(
            style: FilledButton.styleFrom(minimumSize: const Size(64, 40)),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text(AppStrings.revokeLink),
          ),
        ],
      ),
    );
    if (!(confirmed ?? false) || _busy) {
      return;
    }
    setState(() => _busy = true);
    try {
      await widget.repo.revokeGroupInvite(widget.conversationId);
      if (!mounted) {
        return;
      }
      setState(() {
        _invite = null;
        _revoked = true;
        _busy = false;
      });
      widget.onMessage(AppStrings.inviteLinkRevoked);
    } catch (error) {
      if (!mounted) {
        return;
      }
      setState(() => _busy = false);
      widget.onMessage(widget.errorMapper(error));
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final invite = _invite;
    final url =
        invite == null ? null : L2LRepository.buildInviteUrl(invite.token);

    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    AppAvatar(
                      name: widget.groupName,
                      photoPath: widget.groupAvatar,
                      radius: 24,
                      isGroup: true,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            widget.groupName,
                            style: Theme.of(context).textTheme.titleMedium,
                            overflow: TextOverflow.ellipsis,
                          ),
                          Text(
                            AppStrings.inviteViaLink,
                            style: Theme.of(context)
                                .textTheme
                                .bodySmall
                                ?.copyWith(color: colorScheme.onSurfaceVariant),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                if (_busy && !_loading) const LinearProgressIndicator(),
                if (_loading)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 28),
                    child: Center(child: CircularProgressIndicator()),
                  )
                else if (_error != null)
                  Column(
                    children: [
                      Text(
                        _error!,
                        textAlign: TextAlign.center,
                        style: TextStyle(color: colorScheme.error),
                      ),
                      const SizedBox(height: 12),
                      FilledButton(
                        onPressed: _loadInvite,
                        child: const Text(AppStrings.retry),
                      ),
                    ],
                  )
                else if (_revoked || url == null)
                  Column(
                    children: [
                      Text(
                        AppStrings.inviteLinkInactive,
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                              color: colorScheme.onSurfaceVariant,
                            ),
                      ),
                      const SizedBox(height: 16),
                      FilledButton.icon(
                        onPressed: _busy ? null : () => _loadInvite(),
                        icon: const Icon(Icons.link),
                        label: const Text(AppStrings.generateNewLink),
                      ),
                    ],
                  )
                else ...[
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: AppColors.secondarySurface,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: AppColors.border),
                    ),
                    child: SelectableText(
                      url,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                            color: AppColors.primaryDeep,
                            fontWeight: FontWeight.w600,
                          ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    AppStrings.inviteLinkNotice,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                        ),
                  ),
                  if (_statusMessage != null) ...[
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: colorScheme.primaryContainer,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        _statusMessage!,
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                              color: colorScheme.onPrimaryContainer,
                              fontWeight: FontWeight.w600,
                            ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),
                  ListTile(
                    leading: const Icon(Icons.copy_outlined),
                    title: const Text(AppStrings.copyLink),
                    onTap: _busy ? null : () => _copyLink(url),
                  ),
                  ListTile(
                    leading: const Icon(Icons.share_outlined),
                    title: const Text(AppStrings.shareLink),
                    onTap: _busy ? null : () => _shareLink(url),
                  ),
                  ListTile(
                    leading: const Icon(Icons.refresh_outlined),
                    title: const Text(AppStrings.resetLink),
                    onTap: _busy ? null : _confirmReset,
                  ),
                  ListTile(
                    leading: Icon(
                      Icons.link_off_outlined,
                      color: colorScheme.error,
                    ),
                    title: Text(
                      AppStrings.revokeLink,
                      style: TextStyle(color: colorScheme.error),
                    ),
                    onTap: _busy ? null : _confirmRevoke,
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ShareInviteToChatSheet extends StatefulWidget {
  const _ShareInviteToChatSheet({
    required this.currentConversationId,
    required this.shareText,
    required this.repo,
    required this.errorMapper,
  });

  final String currentConversationId;
  final String shareText;
  final L2LRepository repo;
  final String Function(Object error) errorMapper;

  @override
  State<_ShareInviteToChatSheet> createState() =>
      _ShareInviteToChatSheetState();
}

class _ShareInviteToChatSheetState extends State<_ShareInviteToChatSheet> {
  final TextEditingController _searchController = TextEditingController();
  final Set<String> _selectedIds = {};
  List<dynamic> _chats = [];
  bool _loading = true;
  bool _sending = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadChats();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadChats() async {
    try {
      final all = await widget.repo.listConversations();
      if (!mounted) return;
      setState(() {
        _chats = all
            .where((c) => !c.isGroup && c.id != widget.currentConversationId)
            .toList(growable: false);
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = widget.errorMapper(e);
        _loading = false;
      });
    }
  }

  Future<void> _send() async {
    if (_selectedIds.isEmpty || _sending) return;
    setState(() {
      _sending = true;
      _error = null;
    });
    var sent = 0;
    try {
      final now = DateTime.now().microsecondsSinceEpoch;
      for (final chatId in _selectedIds) {
        final rawHex = (now + sent).toRadixString(16).padLeft(12, '0');
        final tsHex = rawHex.substring(rawHex.length - 12);
        final clientUuid =
            '${tsHex.substring(0, 8)}-${tsHex.substring(8, 12)}-4000-8000-$tsHex';
        await widget.repo.sendMessage(
          conversationId: chatId,
          clientMessageId: clientUuid,
          text: widget.shareText,
        );
        sent++;
      }
      if (mounted) Navigator.pop(context, sent);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _sending = false;
        _error = widget.errorMapper(e);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final query = _searchController.text.trim().toLowerCase();
    final filtered = query.isEmpty
        ? _chats
        : _chats
              .where((c) => (c.name as String).toLowerCase().contains(query))
              .toList(growable: false);

    return SafeArea(
      child: SizedBox(
        height: MediaQuery.of(context).size.height * 0.72,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'Send invite to...',
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  TextButton.icon(
                    onPressed: _sending
                        ? null
                        : () async {
                            await Clipboard.setData(
                              ClipboardData(text: widget.shareText),
                            );
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text(AppStrings.inviteMessageCopied),
                                ),
                              );
                            }
                          },
                    icon: const Icon(Icons.copy_outlined, size: 18),
                    label: const Text('Copy'),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: TextField(
                controller: _searchController,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(
                  hintText: 'Search chats...',
                  prefixIcon: Icon(Icons.search),
                  isDense: true,
                ),
              ),
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                child: Text(
                  _error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
            const SizedBox(height: 8),
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : filtered.isEmpty
                  ? const Center(child: Text('No chats found'))
                  : ListView.builder(
                      itemCount: filtered.length,
                      itemBuilder: (_, index) {
                        final chat = filtered[index];
                        final selected = _selectedIds.contains(chat.id);
                        return CheckboxListTile(
                          value: selected,
                          onChanged: _sending
                              ? null
                              : (checked) {
                                  setState(() {
                                    if (checked ?? false) {
                                      _selectedIds.add(chat.id);
                                    } else {
                                      _selectedIds.remove(chat.id);
                                    }
                                  });
                                },
                          secondary: AppAvatar(
                            name: chat.name,
                            photoPath: chat.photoPath,
                            isGroup: chat.isGroup,
                          ),
                          title: Text(
                            chat.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          subtitle: Text(
                            chat.isGroup ? 'Group' : 'Direct chat',
                          ),
                        );
                      },
                    ),
            ),
            Padding(
              padding: const EdgeInsets.all(16),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: (_selectedIds.isEmpty || _sending) ? null : _send,
                  icon: _sending
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.send),
                  label: Text(
                    _selectedIds.isEmpty
                        ? 'Select chats to send'
                        : 'Send (${_selectedIds.length})',
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
