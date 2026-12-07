import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/constants/app_languages.dart';
import '../../core/constants/app_strings.dart';
import '../../core/router/route_names.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/phone_countries.dart';
import '../../data/l2l_repository.dart';
import '../../models/contact.dart';
import '../../providers/backend_providers.dart';
import '../../providers/chats_provider.dart';
import '../../providers/contacts_provider.dart';
import '../../shared/widgets/app_avatar.dart';
import '../../shared/widgets/empty_state.dart';
import '../settings/profile_photo_picker.dart';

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
  bool _hasAvatarOverride = false;
  String? _localAvatarUrl;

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

  List<GroupMember> _sortedFilteredMembers(String? me) {
    final query = _memberQuery.trim().toLowerCase();
    final filtered = _members.where((m) {
      if (query.isEmpty) {
        return true;
      }
      final role = _roleLabel(m.role).toLowerCase();
      final phone = (m.phone ?? '').toLowerCase();
      return m.name.toLowerCase().contains(query) ||
          role.contains(query) ||
          phone.contains(query);
    }).toList();
    filtered.sort((a, b) {
      final aIsMe = me != null && a.userId == me;
      final bIsMe = me != null && b.userId == me;
      if (aIsMe != bIsMe) {
        return aIsMe ? -1 : 1;
      }
      final rankCmp = _roleRank(a.role).compareTo(_roleRank(b.role));
      if (rankCmp != 0) {
        return rankCmp;
      }
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
    return filtered;
  }

  Future<void> _updateGroupAvatar(String groupName, String? avatarUrl) async {
    final normalized = (avatarUrl ?? '').trim().isEmpty ? null : avatarUrl;
    setState(() {
      _hasAvatarOverride = true;
      _localAvatarUrl = normalized;
    });
    ref
        .read(chatsProvider.notifier)
        .setChatAvatarLocally(widget.chatId, normalized);

    final repo = ref.read(repositoryProvider);
    if (repo == null || !repo.isSignedIn || _busy) {
      return;
    }
    setState(() => _busy = true);
    try {
      await repo.updateGroup(
        conversationId: widget.chatId,
        name: groupName,
        avatarUrl: normalized ?? '',
      );
      await _load();
      await ref.read(chatsProvider.notifier).refresh();
    } on PostgrestException catch (error) {
      if (!error.message.toLowerCase().contains('forbidden')) {
        _showSnack(_errorMessage(error));
      }
    } catch (error) {
      _showSnack(_errorMessage(error));
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  void _showGroupPhotoOptions(String groupName, String? groupAvatar) {
    final hasPhoto = groupAvatar != null && groupAvatar.trim().isNotEmpty;
    showProfilePhotoOptionsSheet(
      context,
      onViewPhoto: hasPhoto
          ? () => viewProfilePhoto(
                context,
                title: groupName,
                photoUrl: groupAvatar,
              )
          : null,
      onCamera: () async {
        final cropped = await pickAndCropProfilePhotoFromCamera(context);
        if (cropped != null && mounted) {
          await _updateGroupAvatar(groupName, cropped);
        }
      },
      onGallery: () async {
        final cropped = await pickAndCropProfilePhotoFromGallery(context);
        if (cropped != null && mounted) {
          await _updateGroupAvatar(groupName, cropped);
        }
      },
      onDelete: () => _updateGroupAvatar(groupName, null),
    );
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
        backgroundColor: AppColors.mainSurface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24),
        ),
        titlePadding: const EdgeInsets.fromLTRB(24, 22, 24, 10),
        contentPadding: const EdgeInsets.fromLTRB(24, 0, 24, 12),
        actionsPadding: const EdgeInsets.fromLTRB(16, 4, 20, 16),
        title: Text(
          AppStrings.removeMember,
          style: Theme.of(dialogContext).textTheme.titleLarge?.copyWith(
                fontSize: 20,
                fontWeight: FontWeight.w500,
                color: AppColors.textPrimary,
              ),
        ),
        content: Text(
          AppStrings.removeMemberConfirm.replaceFirst('{name}', member.name),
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
              AppStrings.removeMember,
              style: TextStyle(
                color: AppColors.error,
                fontWeight: FontWeight.w600,
              ),
            ),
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
    final canPromote =
        (myRole == 'owner' || myRole == 'admin') && !isMe;
    final canRemove =
        !isMe && (myRole == 'owner' || myRole == 'admin');
    final languageName =
        AppLanguages.byCode(member.preferredLanguage)?.nativeName;
    final formattedPhone = PhoneCountries.formatDisplay(member.phone ?? '');

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: AppColors.mainSurface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetContext) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.all(3),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: AppColors.primary.withValues(alpha: 0.25),
                    width: 2,
                  ),
                ),
                child: AppAvatar(
                  name: member.name,
                  photoPath: member.avatarUrl,
                  radius: 38,
                ),
              ),
              const SizedBox(height: 12),
              Text(
                isMe ? '${member.name} (${AppStrings.you})' : member.name,
                style: Theme.of(sheetContext).textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: AppColors.textPrimary,
                    ),
                textAlign: TextAlign.center,
              ),
              if (formattedPhone.isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(
                  formattedPhone,
                  style: Theme.of(sheetContext).textTheme.bodyMedium?.copyWith(
                        color: AppColors.textSecondary,
                        fontWeight: FontWeight.w500,
                      ),
                  textAlign: TextAlign.center,
                ),
              ],
              const SizedBox(height: 10),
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
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.secondarySurface,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: AppColors.border),
                      ),
                      child: Text(
                        languageName,
                        style: Theme.of(sheetContext)
                            .textTheme
                            .labelSmall
                            ?.copyWith(
                              color: AppColors.textPrimary,
                              fontWeight: FontWeight.w600,
                            ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 18),
              if (!isMe)
                _MemberProfileActionTile(
                  icon: Icons.chat_bubble_outline,
                  label: AppStrings.messageMember,
                  iconColor: AppColors.primary,
                  textColor: AppColors.textPrimary,
                  backgroundColor: AppColors.secondarySurface,
                  onTap: () {
                    Navigator.pop(sheetContext);
                    _openDirectChat(member.userId);
                  },
                ),
              if (canPromote) ...[
                const SizedBox(height: 8),
                _MemberProfileActionTile(
                  icon: (member.role == 'owner' || member.role == 'admin')
                      ? Icons.remove_moderator_outlined
                      : Icons.admin_panel_settings_outlined,
                  label: (member.role == 'owner' || member.role == 'admin')
                      ? AppStrings.removeAdmin
                      : AppStrings.makeAdmin,
                  iconColor: AppColors.primaryDeep,
                  textColor: AppColors.textPrimary,
                  backgroundColor: AppColors.secondarySurface,
                  onTap: () {
                    Navigator.pop(sheetContext);
                    _run(
                      (repo) => repo.groupSetRole(
                        widget.chatId,
                        member.userId,
                        (member.role == 'owner' || member.role == 'admin')
                            ? 'member'
                            : 'admin',
                      ),
                    );
                  },
                ),
              ],
              if (canRemove) ...[
                const SizedBox(height: 8),
                _MemberProfileActionTile(
                  icon: Icons.person_remove_outlined,
                  label: AppStrings.removeMember,
                  iconColor: AppColors.error,
                  textColor: AppColors.error,
                  backgroundColor: AppColors.error.withValues(alpha: 0.08),
                  onTap: () {
                    Navigator.pop(sheetContext);
                    _confirmRemoveMember(member);
                  },
                ),
              ],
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
        backgroundColor: AppColors.mainSurface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24),
        ),
        titlePadding: const EdgeInsets.fromLTRB(24, 22, 24, 10),
        contentPadding: const EdgeInsets.fromLTRB(24, 0, 24, 12),
        actionsPadding: const EdgeInsets.fromLTRB(16, 4, 20, 16),
        title: Text(
          AppStrings.clearChat,
          style: Theme.of(dialogContext).textTheme.titleLarge?.copyWith(
                fontSize: 20,
                fontWeight: FontWeight.w500,
                color: AppColors.textPrimary,
              ),
        ),
        content: Text(
          AppStrings.clearChatConfirm,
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
              AppStrings.clearChat,
              style: TextStyle(
                color: AppColors.error,
                fontWeight: FontWeight.w600,
              ),
            ),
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
        backgroundColor: AppColors.mainSurface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24),
        ),
        titlePadding: const EdgeInsets.fromLTRB(24, 22, 24, 10),
        contentPadding: const EdgeInsets.fromLTRB(24, 0, 24, 12),
        actionsPadding: const EdgeInsets.fromLTRB(16, 4, 20, 16),
        title: Text(
          AppStrings.exitGroup,
          style: Theme.of(dialogContext).textTheme.titleLarge?.copyWith(
                fontSize: 20,
                fontWeight: FontWeight.w500,
                color: AppColors.textPrimary,
              ),
        ),
        content: Text(
          AppStrings.exitGroupConfirm,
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
              AppStrings.exitGroup,
              style: TextStyle(
                color: AppColors.error,
                fontWeight: FontWeight.w600,
              ),
            ),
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
    final groupAvatar = _hasAvatarOverride
        ? _localAvatarUrl
        : (_details?.avatarUrl ?? chat?.photoPath);

    final myRole = _members
        .where((m) => m.userId == me)
        .map((m) => m.role)
        .firstOrNull;
    final isAdmin = myRole == 'owner' || myRole == 'admin';
    final canChangePhoto = myRole != null || _members.isEmpty;
    final visibleMembers = _sortedFilteredMembers(me);
    final colorScheme = Theme.of(context).colorScheme;

    return Scaffold(
      backgroundColor: AppColors.chatBackground,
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
                      padding: const EdgeInsets.fromLTRB(16, 10, 16, 20),
                      children: [
                        if (_busy) const LinearProgressIndicator(),
                        Container(
                          decoration: BoxDecoration(
                            gradient: const LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [
                                AppColors.secondarySurface,
                                AppColors.mainSurface,
                              ],
                            ),
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(color: AppColors.border),
                            boxShadow: [
                              BoxShadow(
                                color: AppColors.primary.withValues(alpha: 0.06),
                                blurRadius: 14,
                                offset: const Offset(0, 4),
                              ),
                            ],
                          ),
                          padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                          child: Column(
                            children: [
                              GestureDetector(
                                onTap: canChangePhoto && !_busy
                                    ? () => _showGroupPhotoOptions(
                                          groupName,
                                          groupAvatar,
                                        )
                                    : (groupAvatar != null &&
                                            groupAvatar.trim().isNotEmpty
                                        ? () => viewProfilePhoto(
                                              context,
                                              title: groupName,
                                              photoUrl: groupAvatar,
                                            )
                                        : null),
                                child: Stack(
                                  clipBehavior: Clip.none,
                                  children: [
                                    Container(
                                      padding: const EdgeInsets.all(2.5),
                                      decoration: BoxDecoration(
                                        shape: BoxShape.circle,
                                        color: AppColors.mainSurface,
                                        border: Border.all(
                                          color: AppColors.primary
                                              .withValues(alpha: 0.25),
                                          width: 2,
                                        ),
                                      ),
                                      child: AppAvatar(
                                        name: groupName,
                                        photoPath: groupAvatar,
                                        radius: 36,
                                        isGroup: true,
                                      ),
                                    ),
                                    if (canChangePhoto)
                                      Positioned(
                                        right: -2,
                                        bottom: -2,
                                        child: Container(
                                          width: 28,
                                          height: 28,
                                          decoration: BoxDecoration(
                                            color: AppColors.primary,
                                            shape: BoxShape.circle,
                                            border: Border.all(
                                              color: AppColors.mainSurface,
                                              width: 2,
                                            ),
                                          ),
                                          child: const Icon(
                                            Icons.camera_alt,
                                            size: 14,
                                            color: Colors.white,
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 10),
                              Text(
                                groupName,
                                style: Theme.of(context)
                                    .textTheme
                                    .headlineSmall
                                    ?.copyWith(
                                      fontWeight: FontWeight.w700,
                                      color: AppColors.textPrimary,
                                    ),
                                textAlign: TextAlign.center,
                              ),
                              if (groupDescription != null &&
                                  groupDescription.trim().isNotEmpty) ...[
                                const SizedBox(height: 4),
                                Text(
                                  groupDescription.trim(),
                                  style: Theme.of(context)
                                      .textTheme
                                      .bodyMedium
                                      ?.copyWith(color: AppColors.textSecondary),
                                  textAlign: TextAlign.center,
                                ),
                              ],
                              const SizedBox(height: 8),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 3,
                                ),
                                decoration: BoxDecoration(
                                  color: AppColors.outgoingLight,
                                  borderRadius: BorderRadius.circular(14),
                                ),
                                child: Text(
                                  '${_members.length} ${_members.length == 1 ? 'member' : 'members'}',
                                  style: Theme.of(context)
                                      .textTheme
                                      .labelMedium
                                      ?.copyWith(
                                        color: AppColors.primaryDeep,
                                        fontWeight: FontWeight.w600,
                                      ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 10),
                        if (myRole == null && me != null)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 12),
                            child: Card(
                              color: AppColors.secondarySurface,
                              child: const Padding(
                                padding: EdgeInsets.all(12),
                                child: Row(
                                  children: [
                                    Icon(Icons.info_outline,
                                        color: AppColors.primary),
                                    SizedBox(width: 12),
                                    Expanded(
                                      child: Text(AppStrings.leftGroupNotice),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        if (isAdmin)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 10),
                            child: Material(
                              color: AppColors.mainSurface,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(16),
                                side: const BorderSide(color: AppColors.border),
                              ),
                              clipBehavior: Clip.antiAlias,
                              child: ListTile(
                                dense: true,
                                leading: CircleAvatar(
                                  backgroundColor: AppColors.secondarySurface,
                                  foregroundColor: AppColors.primary,
                                  child: const Icon(Icons.link),
                                ),
                                title: const Text(
                                  AppStrings.inviteViaLink,
                                  style: TextStyle(fontWeight: FontWeight.w600),
                                ),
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
                          padding: const EdgeInsets.only(bottom: 16),
                          child: Material(
                            color: AppColors.mainSurface,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(16),
                              side: const BorderSide(color: AppColors.border),
                            ),
                            clipBehavior: Clip.antiAlias,
                            child: Column(
                              children: [
                                ListTile(
                                  dense: true,
                                  leading: CircleAvatar(
                                    backgroundColor: AppColors.secondarySurface,
                                    foregroundColor: AppColors.primary,
                                    child: const Icon(Icons.photo_library_outlined),
                                  ),
                                  title: const Text(
                                    AppStrings.mediaLinksVoice,
                                    style: TextStyle(fontWeight: FontWeight.w600),
                                  ),
                                  trailing: const Icon(Icons.chevron_right),
                                  onTap: _busy
                                      ? null
                                      : () async {
                                          await context.push(
                                            RouteNames.storageDetail
                                                .replaceFirst(
                                                  ':id',
                                                  Uri.encodeComponent(
                                                    widget.chatId,
                                                  ),
                                                ),
                                          );
                                          await _load();
                                        },
                                ),
                                const Divider(height: 1),
                                ListTile(
                                  dense: true,
                                  leading: CircleAvatar(
                                    backgroundColor: AppColors.secondarySurface,
                                    foregroundColor: AppColors.primary,
                                    child: const Icon(Icons.sd_storage_outlined),
                                  ),
                                  title: const Text(
                                    AppStrings.manageStorage,
                                    style: TextStyle(fontWeight: FontWeight.w600),
                                  ),
                                  trailing: const Icon(Icons.chevron_right),
                                  onTap: _busy
                                      ? null
                                      : () async {
                                          await context.push(
                                            RouteNames.storageDetail
                                                .replaceFirst(
                                                  ':id',
                                                  Uri.encodeComponent(
                                                    widget.chatId,
                                                  ),
                                                ),
                                          );
                                          await _load();
                                        },
                                ),
                              ],
                            ),
                          ),
                        ),
                        Material(
                          color: AppColors.mainSurface,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(18),
                            side: const BorderSide(color: AppColors.border),
                          ),
                          clipBehavior: Clip.antiAlias,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Padding(
                                padding: const EdgeInsets.fromLTRB(
                                  16,
                                  10,
                                  12,
                                  6,
                                ),
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        '${AppStrings.membersHeading} (${_members.length})',
                                        style: Theme.of(context)
                                            .textTheme
                                            .titleMedium
                                            ?.copyWith(
                                              fontWeight: FontWeight.w700,
                                              color: AppColors.textPrimary,
                                            ),
                                      ),
                                    ),
                                    if (isAdmin)
                                      FilledButton.tonalIcon(
                                        style: FilledButton.styleFrom(
                                          backgroundColor:
                                              AppColors.secondarySurface,
                                          foregroundColor: AppColors.primaryDeep,
                                          minimumSize: const Size(0, 38),
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 12,
                                          ),
                                        ),
                                        onPressed: _busy ? null : _addMembers,
                                        icon: const Icon(
                                          Icons.person_add_alt_1,
                                          size: 18,
                                        ),
                                        label: const Text(AppStrings.addMembers),
                                      ),
                                  ],
                                ),
                              ),
                              Padding(
                                padding: const EdgeInsets.fromLTRB(
                                  14,
                                  2,
                                  14,
                                  8,
                                ),
                                child: SizedBox(
                                  height: 40,
                                  child: TextField(
                                    controller: _memberSearchController,
                                    style: const TextStyle(fontSize: 14),
                                    onChanged: (value) =>
                                        setState(() => _memberQuery = value),
                                    decoration: InputDecoration(
                                      hintText: AppStrings.searchMembers,
                                      hintStyle: const TextStyle(fontSize: 13.5),
                                      prefixIcon: const Icon(
                                        Icons.search,
                                        size: 18,
                                      ),
                                      prefixIconConstraints:
                                          const BoxConstraints(
                                        minWidth: 36,
                                        minHeight: 36,
                                      ),
                                      isDense: true,
                                      contentPadding:
                                          const EdgeInsets.symmetric(
                                        horizontal: 12,
                                        vertical: 8,
                                      ),
                                      filled: true,
                                      fillColor: AppColors.secondarySurface,
                                      border: OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(20),
                                        borderSide: const BorderSide(
                                          color: AppColors.border,
                                        ),
                                      ),
                                      enabledBorder: OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(20),
                                        borderSide: const BorderSide(
                                          color: AppColors.border,
                                        ),
                                      ),
                                      suffixIcon: _memberQuery.isEmpty
                                          ? null
                                          : IconButton(
                                              tooltip: AppStrings.clearSearch,
                                              padding: EdgeInsets.zero,
                                              constraints:
                                                  const BoxConstraints(
                                                minWidth: 34,
                                                minHeight: 34,
                                              ),
                                              onPressed: () {
                                                _memberSearchController.clear();
                                                setState(
                                                    () => _memberQuery = '');
                                              },
                                              icon: const Icon(
                                                Icons.close,
                                                size: 18,
                                              ),
                                            ),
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
                                for (var i = 0; i < visibleMembers.length; i++) ...[
                                  if (i > 0)
                                    const Divider(
                                      indent: 70,
                                      height: 1,
                                    ),
                                  _buildMemberTile(
                                    context,
                                    member: visibleMembers[i],
                                    me: me,
                                    myRole: myRole,
                                    isAdmin: isAdmin,
                                  ),
                                ],
                              const SizedBox(height: 6),
                            ],
                          ),
                        ),
                        const SizedBox(height: 14),
                        Material(
                          color: AppColors.mainSurface,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(18),
                            side: const BorderSide(color: AppColors.border),
                          ),
                          clipBehavior: Clip.antiAlias,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Padding(
                                padding: const EdgeInsets.fromLTRB(
                                  16,
                                  14,
                                  16,
                                  4,
                                ),
                                child: Text(
                                  AppStrings.groupActions,
                                  style: Theme.of(context)
                                      .textTheme
                                      .titleMedium
                                      ?.copyWith(
                                        fontWeight: FontWeight.w700,
                                        color: AppColors.textPrimary,
                                      ),
                                ),
                              ),
                              ListTile(
                                leading: CircleAvatar(
                                  radius: 18,
                                  backgroundColor:
                                      AppColors.error.withValues(alpha: 0.1),
                                  child: Icon(
                                    Icons.remove_circle_outline,
                                    size: 18,
                                    color: colorScheme.error,
                                  ),
                                ),
                                title: Text(
                                  AppStrings.clearChat,
                                  style: TextStyle(
                                    color: colorScheme.error,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                onTap: _busy ? null : _clearChat,
                              ),
                              if (myRole != null) ...[
                                const Divider(indent: 68, height: 1),
                                ListTile(
                                  leading: CircleAvatar(
                                    radius: 18,
                                    backgroundColor:
                                        AppColors.error.withValues(alpha: 0.1),
                                    child: Icon(
                                      Icons.exit_to_app,
                                      size: 18,
                                      color: colorScheme.error,
                                    ),
                                  ),
                                  title: Text(
                                    AppStrings.exitGroup,
                                    style: TextStyle(
                                      color: colorScheme.error,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  onTap: _busy
                                      ? null
                                      : () => _exitGroup(me, myRole),
                                ),
                              ],
                            ],
                          ),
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
    final canPromote =
        (myRole == 'owner' || myRole == 'admin') && !isMe;
    final canRemove =
        !isMe && (myRole == 'owner' || myRole == 'admin');
    final languageName =
        AppLanguages.byCode(member.preferredLanguage)?.nativeName;
    final formattedPhone = PhoneCountries.formatDisplay(member.phone ?? '');
    final subtitleText = formattedPhone.isNotEmpty
        ? formattedPhone
        : languageName;

    final showRoleTag =
        member.role == 'owner' || member.role == 'admin';
    final showMenu = isAdmin && (canPromote || canRemove);
    Widget? trailing;
    if (showRoleTag || showMenu) {
      trailing = Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (showRoleTag)
            _RoleChip(
              label: _roleLabel(member.role),
              highlighted: true,
            ),
          if (showMenu)
            PopupMenuButton<String>(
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
                    value: (member.role == 'owner' || member.role == 'admin')
                        ? 'member'
                        : 'admin',
                    child: Text(
                      (member.role == 'owner' || member.role == 'admin')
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
        ],
      );
    }

    return ListTile(
      leading: AppAvatar(name: member.name, photoPath: member.avatarUrl),
      title: Text(
        isMe ? '${member.name} (${AppStrings.you})' : member.name,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontWeight: FontWeight.w500),
      ),
      subtitle: subtitleText == null
          ? null
          : Text(
              subtitleText,
              style: const TextStyle(
                color: AppColors.textSecondary,
                fontSize: 13,
              ),
            ),
      onTap: isMe
          ? null
          : () => _showMemberProfile(member, me: me, myRole: myRole),
      trailing: trailing,
    );
  }
}

class _RoleChip extends StatelessWidget {
  const _RoleChip({required this.label, required this.highlighted});

  final String label;
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
      decoration: BoxDecoration(
        color: highlighted ? AppColors.outgoingLight : AppColors.secondarySurface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: highlighted
              ? AppColors.primary.withValues(alpha: 0.28)
              : AppColors.border,
        ),
      ),
      child: Text(
        label,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color:
                  highlighted ? AppColors.primaryDeep : AppColors.textSecondary,
              fontWeight: FontWeight.w600,
            ),
      ),
    );
  }
}

class _MemberProfileActionTile extends StatelessWidget {
  const _MemberProfileActionTile({
    required this.icon,
    required this.label,
    required this.iconColor,
    required this.textColor,
    required this.backgroundColor,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final Color iconColor;
  final Color textColor;
  final Color backgroundColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: backgroundColor,
      borderRadius: BorderRadius.circular(14),
      clipBehavior: Clip.antiAlias,
      child: ListTile(
        leading: Icon(icon, color: iconColor),
        title: Text(
          label,
          style: TextStyle(
            color: textColor,
            fontWeight: FontWeight.w600,
          ),
        ),
        onTap: onTap,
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
