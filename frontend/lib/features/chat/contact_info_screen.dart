import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/constants/app_languages.dart';
import '../../core/constants/app_strings.dart';
import '../../core/router/route_names.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/device_contacts_service.dart';
import '../../core/utils/phone_countries.dart';
import '../../data/l2l_repository.dart';
import '../../models/app_language.dart';
import '../../models/chat.dart';
import '../../models/chat_storage_info.dart';
import '../../providers/backend_providers.dart';
import '../../providers/chats_provider.dart';
import '../../providers/contacts_provider.dart';
import '../../providers/profile_provider.dart';
import '../../providers/storage_provider.dart';
import '../../shared/widgets/app_avatar.dart';
import '../../shared/widgets/empty_state.dart';
import '../settings/profile_photo_picker.dart';
import 'photo_viewer_screen.dart';

/// Direct chat Contact Info screen:
/// - Avatar, name, phone number, language, and Edit Contact (syncs to phone on mobile)
/// - Shared images + Manage Storage shortcut
/// - Groups in common list
/// - Clear chat history & Block / Unblock contact
class ContactInfoScreen extends ConsumerStatefulWidget {
  const ContactInfoScreen({
    required this.chatId,
    this.showMessageButton = false,
    super.key,
  });

  final String chatId;
  final bool showMessageButton;

  @override
  ConsumerState<ContactInfoScreen> createState() => _ContactInfoScreenState();
}

class _ContactInfoScreenState extends ConsumerState<ContactInfoScreen> {
  DirectContactInfo? _info;
  List<CommonGroup> _commonGroups = const [];
  ChatStorageInfo? _storageInfo;
  String? _chatLanguageCode;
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

  Future<void> _load() async {
    final repo = ref.read(repositoryProvider);
    final chats = ref.read(chatsProvider);
    final chat = chats.where((c) => c.id == widget.chatId).firstOrNull;
    if (repo == null || !repo.isSignedIn) {
      if (mounted) {
        setState(() => _loading = false);
      }
      return;
    }

    if (mounted) {
      setState(() {
        _loading = _info == null;
        _loadError = null;
      });
    }

    try {
      final info = await repo.fetchDirectContactInfo(widget.chatId);
      String? chatLang;
      try {
        chatLang = await repo.getConversationLanguage(widget.chatId);
      } catch (_) {}
      List<CommonGroup> groups = const [];
      if (info != null) {
        try {
          groups = await repo.groupsInCommon(info.userId);
        } catch (_) {}
      }

      ChatStorageInfo? storageInfo;
      try {
        final cleanup = ref.read(chatCleanupProvider);
        storageInfo = await repo.fetchChatStorage(
          chat ??
              Chat(
                id: widget.chatId,
                name: info?.name ?? '',
                photoPath: info?.avatarUrl,
              ),
          clearedUpToSequence: cleanup.cutoffFor(widget.chatId),
          clearedCategories: cleanup.categoriesFor(widget.chatId),
          clearedItemIds: cleanup.itemsFor(widget.chatId),
        );
      } catch (_) {}

      if (!mounted) {
        return;
      }
      setState(() {
        _info = info;
        _chatLanguageCode = chatLang;
        _commonGroups = groups;
        _storageInfo = storageInfo;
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

  void _showSnack(String message) {
    if (!mounted) {
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  Future<void> _editContact(DirectContactInfo info) async {
    final result = await showDialog<({String name, String phone})>(
      context: context,
      builder: (_) => _EditContactDialog(
        initialName: info.name,
        initialPhone: info.phone ?? '',
      ),
    );

    if (result == null || result.name.isEmpty || _busy) {
      return;
    }
    final nextName = result.name;
    final nextPhone = result.phone;

    final repo = ref.read(repositoryProvider);
    if (repo == null) {
      return;
    }

    setState(() => _busy = true);
    try {
      await repo.saveContactOverride(
        contactUserId: info.userId,
        name: nextName,
        phone: nextPhone,
      );

      final syncResult = await DeviceContactsService.updateOrCreateContact(
        oldName: info.name,
        oldPhone: info.phone ?? '',
        newName: nextName,
        newPhone: nextPhone,
      );

      await Future.wait([
        ref.read(chatsProvider.notifier).refresh(),
        ref.read(contactsProvider.notifier).refresh(),
      ]);
      await _load();

      switch (syncResult) {
        case DeviceContactSyncResult.updated:
        case DeviceContactSyncResult.created:
          _showSnack(AppStrings.contactUpdatedWithPhone);
        case DeviceContactSyncResult.permissionDenied:
          _showSnack(AppStrings.contactUpdatedPhonePermissionDenied);
        case DeviceContactSyncResult.unsupportedPlatform:
          _showSnack(AppStrings.contactUpdatedPhoneDesktopNote);
        case DeviceContactSyncResult.failed:
          _showSnack(AppStrings.contactUpdated);
      }
    } catch (_) {
      _showSnack(AppStrings.actionFailed);
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _clearChat() async {
    final confirmed = await showDialog<bool>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            title: const Text(AppStrings.clearChatConfirmTitle),
            content: const Text(AppStrings.clearChatConfirm),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext, false),
                child: const Text(AppStrings.cancel),
              ),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.error,
                  foregroundColor: Colors.white,
                  minimumSize: const Size(84, 40),
                ),
                onPressed: () => Navigator.pop(dialogContext, true),
                child: const Text(AppStrings.clearChat),
              ),
            ],
          ),
        ) ??
        false;

    if (!confirmed || _busy) {
      return;
    }

    setState(() => _busy = true);
    try {
      await ref.read(chatsProvider.notifier).clearChatHistory(widget.chatId);
      await ref.read(storageProvider.notifier).clearChat(widget.chatId);
      await _load();
      _showSnack(AppStrings.chatCleared);
    } catch (_) {
      _showSnack(AppStrings.actionFailed);
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _toggleBlock(DirectContactInfo info) async {
    final repo = ref.read(repositoryProvider);
    if (repo == null || _busy) {
      return;
    }

    final currentlyBlockedByMe = info.blockedByMe;
    final confirmed = await showDialog<bool>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            title: Text(
              (currentlyBlockedByMe
                      ? AppStrings.unblockConfirmTitle
                      : AppStrings.blockConfirmTitle)
                  .replaceFirst('{name}', info.name),
            ),
            content: Text(
              (currentlyBlockedByMe
                      ? AppStrings.unblockConfirmMessage
                      : AppStrings.blockConfirmMessage)
                  .replaceFirst('{name}', info.name),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext, false),
                child: const Text(AppStrings.cancel),
              ),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor:
                      currentlyBlockedByMe ? AppColors.primary : AppColors.error,
                  foregroundColor: Colors.white,
                  minimumSize: const Size(84, 40),
                ),
                onPressed: () => Navigator.pop(dialogContext, true),
                child: Text(
                  currentlyBlockedByMe ? AppStrings.unblock : AppStrings.block,
                ),
              ),
            ],
          ),
        ) ??
        false;

    if (!confirmed) {
      return;
    }

    setState(() => _busy = true);
    try {
      if (currentlyBlockedByMe) {
        await repo.unblockUser(info.userId);
      } else {
        await repo.blockUser(info.userId);
      }
      ref.read(chatMembershipTickProvider(widget.chatId).notifier).state++;
      await _load();
      _showSnack(
        (currentlyBlockedByMe
                ? AppStrings.contactUnblocked
                : AppStrings.contactBlocked)
            .replaceFirst('{name}', info.name),
      );
    } catch (_) {
      _showSnack(AppStrings.actionFailed);
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _selectPersonalLanguage(AppLanguage? globalLanguage) async {
    final repo = ref.read(repositoryProvider);
    if (repo == null || _busy) {
      return;
    }

    final globalName = globalLanguage?.nativeName ?? AppStrings.languageLabel;
    final selectedCode = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                child: Text(
                  AppStrings.personalTranslationLanguage,
                  style: Theme.of(sheetContext).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                ),
              ),
              ListTile(
                leading: Icon(
                  _chatLanguageCode == null
                      ? Icons.radio_button_checked
                      : Icons.radio_button_off,
                  color: AppColors.primary,
                ),
                title: Text(
                  AppStrings.useGlobalLanguage.replaceFirst(
                    '{language}',
                    globalName,
                  ),
                ),
                onTap: () => Navigator.pop(sheetContext, ''),
              ),
              const Divider(height: 1),
              for (final lang in AppLanguages.supported)
                ListTile(
                  leading: Icon(
                    _chatLanguageCode == lang.code
                        ? Icons.radio_button_checked
                        : Icons.radio_button_off,
                    color: AppColors.primary,
                  ),
                  title: Text(lang.nativeName),
                  subtitle: Text(lang.name),
                  onTap: () => Navigator.pop(sheetContext, lang.code),
                ),
            ],
          ),
        ),
      ),
    );

    if (selectedCode == null) {
      return;
    }
    final nextOverride = selectedCode.isEmpty ? null : selectedCode;
    if (nextOverride == _chatLanguageCode) {
      return;
    }

    setState(() => _busy = true);
    try {
      await repo.setConversationLanguage(widget.chatId, nextOverride);
      try {
        await repo.ensureTranslations(widget.chatId);
        await repo.kickTranslations();
      } catch (_) {}
      ref.read(chatMembershipTickProvider(widget.chatId).notifier).state++;
      ref.invalidate(chatLanguageProvider(widget.chatId));
      ref.invalidate(messagesProvider(widget.chatId));
      await ref.read(chatsProvider.notifier).refresh();
      await _load();
      _showSnack(AppStrings.translationLanguageUpdated);
    } catch (_) {
      _showSnack(AppStrings.actionFailed);
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _openChatMedia() async {
    await context.push(
      RouteNames.chatMedia.replaceFirst(
        ':id',
        Uri.encodeComponent(widget.chatId),
      ),
    );
    await _load();
  }

  Future<void> _openManageStorage() async {
    await context.push(
      RouteNames.storageDetail.replaceFirst(
        ':id',
        Uri.encodeComponent(widget.chatId),
      ),
    );
    await _load();
  }

  Future<void> _updateContactAvatar(String? avatarUrl) async {
    final normalized =
        (avatarUrl ?? '').trim().isEmpty ? null : avatarUrl!.trim();
    setState(() {
      _hasAvatarOverride = true;
      _localAvatarUrl = normalized;
    });
    ref
        .read(chatsProvider.notifier)
        .setChatAvatarLocally(widget.chatId, normalized);

    final repo = ref.read(repositoryProvider);
    final contactUserId = _info?.userId;
    if (repo == null || !repo.isSignedIn || contactUserId == null || _busy) {
      return;
    }
    setState(() => _busy = true);
    try {
      await repo.saveContactAvatarOverride(
        contactUserId: contactUserId,
        avatarUrl: normalized,
      );
      await Future.wait([
        ref.read(chatsProvider.notifier).refresh(),
        ref.read(contactsProvider.notifier).refresh(),
      ]);
      await _load();
    } catch (_) {
      _showSnack(AppStrings.actionFailed);
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  void _showContactPhotoOptions(String contactName, String? currentAvatar) {
    final hasPhoto = currentAvatar != null && currentAvatar.trim().isNotEmpty;
    showProfilePhotoOptionsSheet(
      context,
      onViewPhoto: hasPhoto
          ? () => viewProfilePhoto(
                context,
                title: contactName,
                photoUrl: currentAvatar,
              )
          : null,
      onCamera: () async {
        final cropped = await pickAndCropProfilePhotoFromCamera(context);
        if (cropped != null && mounted) {
          await _updateContactAvatar(cropped);
        }
      },
      onGallery: () async {
        final cropped = await pickAndCropProfilePhotoFromGallery(context);
        if (cropped != null && mounted) {
          await _updateContactAvatar(cropped);
        }
      },
      onDelete: () => _updateContactAvatar(null),
    );
  }

  @override
  Widget build(BuildContext context) {
    final chats = ref.watch(chatsProvider);
    final chatFallback =
        chats.where((c) => c.id == widget.chatId).firstOrNull;
    final info = _info;
    final displayName = info?.name.isNotEmpty == true
        ? info!.name
        : (chatFallback?.name ?? AppStrings.contactInfo);
    final displayAvatar = _hasAvatarOverride
        ? _localAvatarUrl
        : (info?.avatarUrl ?? chatFallback?.photoPath);
    final rawPhone = info?.phone?.trim() ?? '';
    final formattedPhone = rawPhone.isEmpty
        ? ''
        : PhoneCountries.formatDisplay(rawPhone);
    final displayPhone = formattedPhone.isNotEmpty
        ? formattedPhone
        : (rawPhone.isNotEmpty ? rawPhone : AppStrings.phoneNumberUnavailable);
    final globalLanguage = ref.watch(profileProvider)?.preferredLanguage;
    final overrideLanguage = AppLanguages.byCode(_chatLanguageCode);
    final effectiveLanguageLabel = overrideLanguage != null
        ? overrideLanguage.nativeName
        : AppStrings.useGlobalLanguage.replaceFirst(
            '{language}',
            globalLanguage?.nativeName ?? AppStrings.languageLabel,
          );
    final imageItems = _storageInfo?.imageItems ?? const <ChatStorageItem>[];
    final storageBytes = _storageInfo?.totalBytes ?? 0;

    return Scaffold(
      backgroundColor: AppColors.chatBackground,
      appBar: AppBar(
        title: const Text(AppStrings.contactInfo),
        actions: [
          if (info != null && !_loading)
            IconButton(
              tooltip: AppStrings.editContact,
              onPressed: _busy ? null : () => _editContact(info),
              icon: const Icon(Icons.edit_outlined),
            ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _loadError != null && info == null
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
                    child: RefreshIndicator(
                      onRefresh: _load,
                      child: ListView(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 14,
                        ),
                        children: [
                          if (_busy)
                            const Padding(
                              padding: EdgeInsets.only(bottom: 10),
                              child: LinearProgressIndicator(),
                            ),
                          _ProfileCard(
                            name: displayName,
                            phone: displayPhone,
                            avatarUrl: displayAvatar,
                            onAvatarTap: _busy
                                ? null
                                : () => _showContactPhotoOptions(
                                      displayName,
                                      displayAvatar,
                                    ),
                          ),
                          if (widget.showMessageButton) ...[
                            const SizedBox(height: 12),
                            Center(
                              child: MouseRegion(
                                cursor: SystemMouseCursors.click,
                                child: FilledButton.icon(
                                  onPressed: () => context.push(
                                    RouteNames.chat.replaceFirst(
                                      ':id',
                                      Uri.encodeComponent(widget.chatId),
                                    ),
                                  ),
                                  icon: const Icon(Icons.chat_outlined, size: 18),
                                  label: const Text('Message'),
                                ),
                              ),
                            ),
                          ],
                          const SizedBox(height: 16),
                          _PersonalLanguageCard(
                            selectedLabel: effectiveLanguageLabel,
                            onTap: _busy
                                ? null
                                : () => _selectPersonalLanguage(globalLanguage),
                          ),
                          const SizedBox(height: 16),
                          _MediaAndStorageCard(
                            images: imageItems,
                            mediaBytes: storageBytes,
                            onOpenMedia: _openChatMedia,
                            onManageStorage: _openManageStorage,
                            onImageTap: (item) async {
                              final changed = await openStoragePhotoViewer(
                                context: context,
                                chatId: widget.chatId,
                                senderName: displayName,
                                photos: imageItems,
                                selected: item,
                              );
                              if (changed == true) {
                                await _load();
                              }
                            },
                          ),
                          const SizedBox(height: 16),
                          _GroupsInCommonCard(
                            groups: _commonGroups,
                            onGroupTap: (group) => context.push(
                              RouteNames.chat.replaceFirst(
                                ':id',
                                Uri.encodeComponent(group.id),
                              ),
                            ),
                          ),
                          const SizedBox(height: 16),
                          _ContactActionsCard(
                            contactName: displayName,
                            blockedByMe: info?.blockedByMe ?? false,
                            blockedByOther: info?.blockedByOther ?? false,
                            busy: _busy,
                            onClearChat: _clearChat,
                            onToggleBlock:
                                info == null ? null : () => _toggleBlock(info),
                          ),
                          const SizedBox(height: 24),
                        ],
                      ),
                    ),
                  ),
                ),
    );
  }
}

class _ProfileCard extends StatelessWidget {
  const _ProfileCard({
    required this.name,
    required this.phone,
    required this.avatarUrl,
    this.onAvatarTap,
  });

  final String name;
  final String phone;
  final String? avatarUrl;
  final VoidCallback? onAvatarTap;

  @override
  Widget build(BuildContext context) {
    return Container(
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
          MouseRegion(
            cursor: onAvatarTap != null
                ? SystemMouseCursors.click
                : SystemMouseCursors.basic,
            child: GestureDetector(
              onTap: onAvatarTap,
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  Container(
                    padding: const EdgeInsets.all(2.5),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: AppColors.mainSurface,
                      border: Border.all(
                        color: AppColors.primary.withValues(alpha: 0.25),
                        width: 2,
                      ),
                    ),
                    child: AppAvatar(
                      name: name,
                      photoPath: avatarUrl,
                      radius: 36,
                    ),
                  ),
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
          ),
          const SizedBox(height: 10),
          Text(
            name,
            style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                  color: AppColors.textPrimary,
                  fontWeight: FontWeight.w700,
                ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 4),
          Text(
            phone,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: AppColors.textSecondary,
                  fontWeight: FontWeight.w500,
                ),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }
}

class _PersonalLanguageCard extends StatelessWidget {
  const _PersonalLanguageCard({
    required this.selectedLabel,
    this.onTap,
  });

  final String selectedLabel;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.mainSurface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: AppColors.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: ListTile(
        leading: const Icon(
          Icons.translate,
          color: AppColors.primaryDeep,
        ),
        title: const Text(
          AppStrings.personalTranslationLanguage,
          style: TextStyle(fontWeight: FontWeight.w600),
        ),
        subtitle: Text(
          '$selectedLabel\n${AppStrings.personalTranslationLanguageSubtitle}',
          style: Theme.of(context).textTheme.bodySmall,
        ),
        isThreeLine: true,
        trailing: const Icon(
          Icons.chevron_right,
          color: AppColors.textSecondary,
        ),
        onTap: onTap,
      ),
    );
  }
}

class _MediaAndStorageCard extends StatelessWidget {
  const _MediaAndStorageCard({
    required this.images,
    required this.mediaBytes,
    required this.onOpenMedia,
    required this.onManageStorage,
    required this.onImageTap,
  });

  final List<ChatStorageItem> images;
  final int mediaBytes;
  final VoidCallback onOpenMedia;
  final VoidCallback onManageStorage;
  final ValueChanged<ChatStorageItem> onImageTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.mainSurface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: AppColors.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ListTile(
            leading: const Icon(
              Icons.perm_media_outlined,
              color: AppColors.primaryDeep,
            ),
            title: const Text(
              AppStrings.mediaLinksVoice,
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
            subtitle: Text(
              '${images.length} ${images.length == 1 ? 'photo' : 'photos'}',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            trailing: const Icon(
              Icons.chevron_right,
              color: AppColors.textSecondary,
            ),
            onTap: onOpenMedia,
          ),
          if (images.isEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              child: Text(
                AppStrings.noSharedImages,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: AppColors.textSecondary,
                    ),
              ),
            )
          else
            SizedBox(
              height: 86,
              child: ListView.separated(
                padding: const EdgeInsets.fromLTRB(16, 2, 16, 12),
                scrollDirection: Axis.horizontal,
                itemCount: images.length,
                separatorBuilder: (_, _) => const SizedBox(width: 8),
                itemBuilder: (context, index) {
                  final item = images[index];
                  final provider = AppAvatar.imageProviderFor(item.resolvedUrl);
                  return InkWell(
                    onTap: provider != null ? () => onImageTap(item) : null,
                    borderRadius: BorderRadius.circular(10),
                    child: Container(
                      width: 72,
                      height: 72,
                      decoration: BoxDecoration(
                        color: AppColors.secondarySurface,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: AppColors.border),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: provider != null
                          ? Image(
                              image: provider,
                              fit: BoxFit.cover,
                              errorBuilder: (_, _, _) => const Icon(
                                Icons.image_outlined,
                                color: AppColors.primaryDeep,
                              ),
                            )
                          : Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                const Icon(
                                  Icons.image_outlined,
                                  color: AppColors.primaryDeep,
                                  size: 22,
                                ),
                                const SizedBox(height: 2),
                                Padding(
                                  padding:
                                      const EdgeInsets.symmetric(horizontal: 4),
                                  child: Text(
                                    item.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(fontSize: 10),
                                  ),
                                ),
                              ],
                            ),
                    ),
                  );
                },
              ),
            ),
          const Divider(height: 1),
          ListTile(
            leading: const Icon(
              Icons.sd_storage_outlined,
              color: AppColors.primary,
            ),
            title: const Text(AppStrings.manageStorage),
            subtitle: Text(
              ChatStorageInfo.formatBytes(mediaBytes),
              style: Theme.of(context).textTheme.bodySmall,
            ),
            trailing: const Icon(
              Icons.chevron_right,
              color: AppColors.textSecondary,
            ),
            onTap: onManageStorage,
          ),
        ],
      ),
    );
  }
}

class _GroupsInCommonCard extends StatelessWidget {
  const _GroupsInCommonCard({
    required this.groups,
    required this.onGroupTap,
  });

  final List<CommonGroup> groups;
  final ValueChanged<CommonGroup> onGroupTap;

  @override
  Widget build(BuildContext context) {
    final heading = groups.isEmpty
        ? AppStrings.noGroupsInCommon
        : (groups.length == 1
            ? AppStrings.groupsInCommonSingle
            : AppStrings.groupsInCommonPlural.replaceFirst(
                '{count}',
                '${groups.length}',
              ));

    return Material(
      color: AppColors.mainSurface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: AppColors.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
            child: Text(
              heading,
              style: Theme.of(context).textTheme.titleSmall?.copyWith(
                    color: AppColors.primaryDeep,
                    fontWeight: FontWeight.w700,
                  ),
            ),
          ),
          if (groups.isEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
              child: Text(
                AppStrings.noGroupsSubtitle,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: AppColors.textSecondary,
                    ),
              ),
            )
          else
            for (var i = 0; i < groups.length; i++) ...[
              if (i > 0) const Divider(height: 1, indent: 72),
              ListTile(
                leading: AppAvatar(
                  name: groups[i].name,
                  photoPath: groups[i].avatarUrl,
                  radius: 22,
                  isGroup: true,
                ),
                title: Text(
                  groups[i].name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                subtitle: Text(
                  groups[i].memberNames?.isNotEmpty == true
                      ? groups[i].memberNames!
                      : '${groups[i].memberCount} ${groups[i].memberCount == 1 ? 'member' : 'members'}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                trailing: const Icon(
                  Icons.chevron_right,
                  color: AppColors.textSecondary,
                ),
                onTap: () => onGroupTap(groups[i]),
              ),
            ],
        ],
      ),
    );
  }
}

class _ContactActionsCard extends StatelessWidget {
  const _ContactActionsCard({
    required this.contactName,
    required this.blockedByMe,
    required this.blockedByOther,
    required this.busy,
    required this.onClearChat,
    required this.onToggleBlock,
  });

  final String contactName;
  final bool blockedByMe;
  final bool blockedByOther;
  final bool busy;
  final VoidCallback onClearChat;
  final VoidCallback? onToggleBlock;

  @override
  Widget build(BuildContext context) {
    final blockLabel = (blockedByMe
            ? AppStrings.unblockContact
            : AppStrings.blockContact)
        .replaceFirst('{name}', contactName);

    return Material(
      color: AppColors.mainSurface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: AppColors.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (blockedByOther && !blockedByMe)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              color: AppColors.warningBackground,
              child: Row(
                children: [
                  const Icon(
                    Icons.info_outline,
                    size: 18,
                    color: AppColors.warningText,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      AppStrings.blockedByOtherNotice,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color: AppColors.warningText,
                            fontWeight: FontWeight.w600,
                          ),
                    ),
                  ),
                ],
              ),
            ),
          ListTile(
            leading: const Icon(
              Icons.remove_circle_outline,
              color: AppColors.error,
            ),
            title: const Text(
              AppStrings.clearChat,
              style: TextStyle(
                color: AppColors.error,
                fontWeight: FontWeight.w600,
              ),
            ),
            onTap: busy ? null : onClearChat,
          ),
          const Divider(height: 1, indent: 56),
          ListTile(
            leading: Icon(
              blockedByMe ? Icons.lock_open_outlined : Icons.block,
              color: blockedByMe ? AppColors.primaryDeep : AppColors.error,
            ),
            title: Text(
              blockLabel,
              style: TextStyle(
                color: blockedByMe ? AppColors.primaryDeep : AppColors.error,
                fontWeight: FontWeight.w600,
              ),
            ),
            onTap: busy ? null : onToggleBlock,
          ),
        ],
      ),
    );
  }
}

class _EditContactDialog extends StatefulWidget {
  const _EditContactDialog({
    required this.initialName,
    required this.initialPhone,
  });

  final String initialName;
  final String initialPhone;

  @override
  State<_EditContactDialog> createState() => _EditContactDialogState();
}

class _EditContactDialogState extends State<_EditContactDialog> {
  late final TextEditingController _nameController;
  late final TextEditingController _phoneController;
  String? _validationError;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: widget.initialName);
    _phoneController = TextEditingController(text: widget.initialPhone);
  }

  @override
  void dispose() {
    _nameController.dispose();
    _phoneController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text(AppStrings.editContact),
      content: SizedBox(
        width: 360,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: _nameController,
                textCapitalization: TextCapitalization.words,
                maxLength: 80,
                decoration: const InputDecoration(
                  labelText: AppStrings.name,
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _phoneController,
                keyboardType: TextInputType.phone,
                maxLength: 24,
                decoration: const InputDecoration(
                  labelText: AppStrings.phoneNumber,
                  hintText: '+94 77 123 4567',
                ),
              ),
              if (_validationError != null) ...[
                const SizedBox(height: 6),
                Text(
                  _validationError!,
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.error,
                    fontSize: 12,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text(AppStrings.cancel),
        ),
        FilledButton(
          style: FilledButton.styleFrom(minimumSize: const Size(72, 40)),
          onPressed: () {
            final name = _nameController.text.trim();
            if (name.isEmpty) {
              setState(() => _validationError = AppStrings.invalidName);
              return;
            }
            Navigator.pop(
              context,
              (name: name, phone: _phoneController.text.trim()),
            );
          },
          child: const Text(AppStrings.save),
        ),
      ],
    );
  }
}
