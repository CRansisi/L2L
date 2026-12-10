import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/constants/app_languages.dart';
import '../../core/constants/app_strings.dart';
import '../../core/router/route_names.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/document_service.dart';
import '../../core/utils/local_preferences.dart';
import '../../core/utils/notification_feedback_service.dart';
import '../../core/utils/phone_countries.dart';
import '../../core/utils/system_notification_service.dart';
import '../../data/l2l_repository.dart';
import '../../models/message.dart';
import '../../models/voice_snippet.dart';
import '../../providers/backend_providers.dart';
import '../../providers/chats_provider.dart';
import '../../providers/contacts_provider.dart';
import '../../providers/profile_provider.dart';
import '../../providers/settings_provider.dart';
import '../../providers/storage_provider.dart';
import '../../providers/voice_snippet_provider.dart';
import '../../shared/widgets/app_avatar.dart';
import '../../shared/widgets/empty_state.dart';
import '../settings/camera_capture_screen.dart';
import 'chat_app_bar.dart';
import 'forward_target_sheet.dart';
import 'mention_text.dart';
import 'message_bubble.dart';
import 'message_composer.dart';
import 'photo_send_preview_screen.dart';
import 'photo_viewer_screen.dart';
import 'system_event_bubble.dart';
import 'typing_indicator.dart';
import 'voice_snippet_panel.dart';

enum _SelectionMenuAction { info, copy, pin }

class ChatScreen extends ConsumerStatefulWidget {
  const ChatScreen({required this.chatId, super.key});

  final String chatId;

  @override
  ConsumerState<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends ConsumerState<ChatScreen> {
  final _scrollController = ScrollController();
  bool _showScrollToBottom = false;
  final _picker = ImagePicker();
  Message? _replyTo;
  bool _isActiveMember = true;
  ConversationDetails? _details;
  DirectContactInfo? _directContactInfo;
  DirectBlockStatus _blockStatus = const DirectBlockStatus();
  bool _unblocking = false;
  final Set<String> _selectedIds = <String>{};
  final Map<String, GlobalKey> _messageKeys = <String, GlobalKey>{};
  Set<String> _starredIds = <String>{};
  String? _pinnedMessageId;
  List<ChatPinEvent> _pinEvents = const [];
  bool _pinSaveInFlight = false;
  String? _highlightedMessageId;
  bool _selectionBusy = false;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
    SystemNotificationService.instance.activeChatId = widget.chatId;
    SystemNotificationService.instance.clearChatNotification(widget.chatId);
    _syncConversationState();
    _loadLocalMessageStates();
    Future.microtask(() {
      if (mounted) {
        ref.read(chatsProvider.notifier).markChatReadLocally(widget.chatId);
        ref.read(messagesProvider(widget.chatId).notifier).reload();
      }
    });
  }

  Future<void> _loadLocalMessageStates() async {
    final starred = await LocalPreferences.loadStarredIds();
    final userId = ref.read(repositoryProvider)?.userId ??
        ref.read(sessionUserIdProvider).valueOrNull;
    final pinned = await LocalPreferences.loadPinnedChatStates(userId: userId);
    if (mounted) {
      setState(() {
        _starredIds = starred;
        final state = pinned[widget.chatId];
        _pinnedMessageId = state?.activeMessageId;
        _pinEvents = state?.events ?? const [];
      });
    }
  }

  @override
  void dispose() {
    if (SystemNotificationService.instance.activeChatId == widget.chatId) {
      SystemNotificationService.instance.activeChatId = null;
    }
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_scrollController.hasClients) return;
    final show = _scrollController.offset > 160;
    if (show != _showScrollToBottom) {
      setState(() => _showScrollToBottom = show);
    }
  }

  Future<void> _openSenderInfo(Message message) async {
    final userId = message.senderId;
    if (userId == null || !mounted) return;
    final chats = ref.read(chatsProvider);
    final existingDirect = chats.where(
      (c) =>
          !c.isGroup &&
          (c.otherUserId == userId ||
              (message.senderName != null && c.name == message.senderName)),
    );
    final groupMembers =
        ref.read(groupMembersProvider(widget.chatId)).valueOrNull ??
            const <GroupMember>[];
    final memberMatch =
        groupMembers.where((m) => m.userId == userId).firstOrNull;
    final photoPath = (message.senderPhotoPath ?? '').trim().isNotEmpty
        ? message.senderPhotoPath!.trim()
        : ((memberMatch?.avatarUrl ?? '').trim().isNotEmpty
            ? memberMatch!.avatarUrl!.trim()
            : existingDirect
                .map((c) => (c.photoPath ?? '').trim())
                .where((p) => p.isNotEmpty)
                .firstOrNull);
    final name = (message.senderName?.trim().isNotEmpty ?? false)
        ? message.senderName!.trim()
        : (message.senderPhone ?? 'Member');
    final rawPhone = (message.senderPhone ?? '').trim().isNotEmpty
        ? message.senderPhone!.trim()
        : (memberMatch?.phone ?? '').trim();
    final formattedPhone =
        rawPhone.isEmpty ? '' : PhoneCountries.formatDisplay(rawPhone);
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              AppAvatar(
                name: name,
                photoPath: photoPath,
                radius: 36,
              ),
              const SizedBox(height: 12),
              Text(
                name,
                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              if (formattedPhone.isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(
                  formattedPhone,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: MouseRegion(
                      cursor: SystemMouseCursors.click,
                      child: FilledButton.icon(
                        onPressed: () async {
                          Navigator.pop(sheetContext);
                          final repo = ref.read(repositoryProvider);
                          if (repo == null) return;
                          try {
                            final directChatId = existingDirect.isNotEmpty
                                ? existingDirect.first.id
                                : await repo.createDirect(userId);
                            if (!mounted) return;
                            await context.push(
                              RouteNames.chat.replaceFirst(
                                ':id',
                                Uri.encodeComponent(directChatId),
                              ),
                            );
                          } catch (_) {}
                        },
                        icon: const Icon(Icons.chat_outlined, size: 18),
                        label: const Text('Message'),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: MouseRegion(
                      cursor: SystemMouseCursors.click,
                      child: OutlinedButton.icon(
                        onPressed: () async {
                          Navigator.pop(sheetContext);
                          final repo = ref.read(repositoryProvider);
                          if (repo == null) return;
                          try {
                            final directChatId = existingDirect.isNotEmpty
                                ? existingDirect.first.id
                                : await repo.createDirect(userId);
                            if (!mounted) return;
                            await context.push(
                              '${RouteNames.contactInfo.replaceFirst(':id', Uri.encodeComponent(directChatId))}?fromGroup=1',
                            );
                          } catch (_) {}
                        },
                        icon: const Icon(Icons.info_outline, size: 18),
                        label: const Text('Info'),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _scrollToLatest() {
    if (!_scrollController.hasClients) {
      return;
    }
    _scrollController.animateTo(
      0,
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOut,
    );
  }

  Future<void> _syncConversationState() async {
    final repo = ref.read(repositoryProvider);
    if (repo == null || !repo.isSignedIn) {
      return;
    }
    try {
      final results = await Future.wait([
        repo.isActiveMember(widget.chatId),
        repo.conversationDetails(widget.chatId),
        repo.getDirectBlockStatus(widget.chatId),
      ]);
      ChatPinState? remotePinState;
      var hasRemotePinResult = false;
      if (!_pinSaveInFlight) {
        try {
          final remoteMap = await repo.fetchPinnedMessageStates(
            conversationId: widget.chatId,
          );
          hasRemotePinResult = true;
          remotePinState = remoteMap[widget.chatId];
          if (remotePinState != null) {
            final uid = repo.userId;
            final cached = await LocalPreferences.loadPinnedChatStates(
              userId: uid,
            );
            cached[widget.chatId] = remotePinState;
            await LocalPreferences.savePinnedChatStates(cached, userId: uid);
          }
        } catch (_) {}
      }
      if (!mounted) {
        return;
      }
      final active = results[0] as bool;
      final details = results[1] as ConversationDetails?;
      final blockStatus = results[2] as DirectBlockStatus;
      DirectContactInfo? directInfo = _directContactInfo;
      if (!(details?.isGroup ?? false)) {
        try {
          directInfo = await repo.fetchDirectContactInfo(widget.chatId);
        } catch (_) {}
      }
      if (!mounted) {
        return;
      }
      setState(() {
        _isActiveMember = active;
        _details = details;
        _directContactInfo = directInfo;
        _blockStatus = blockStatus;
        if (!_isActiveMember || _blockStatus.isBlocked) {
          _replyTo = null;
        }
        if (hasRemotePinResult && !_pinSaveInFlight && remotePinState != null) {
          _pinnedMessageId = remotePinState.activeMessageId;
          _pinEvents = remotePinState.events;
        }
      });
    } catch (_) {
      // Keep current membership state when offline.
    }
  }

  void _sendMessage(String text) {
    if (!_isActiveMember || _blockStatus.isBlocked) {
      return;
    }
    final reply = _replyTo;
    setState(() => _replyTo = null);
    NotificationFeedbackService.instance.playConversationTone(
      ref.read(settingsProvider),
    );

    final replySenderName = reply == null
        ? null
        : (reply.isOutgoing
            ? AppStrings.you
            : ((reply.senderName?.trim().isNotEmpty ?? false)
                ? reply.senderName!.trim()
                : (reply.senderPhone?.trim().isNotEmpty ?? false)
                    ? reply.senderPhone!.trim()
                    : null));

    final replyPreviewText = reply == null
        ? null
        : (reply.text.isNotEmpty ? reply.text : reply.originalText);

    ref
        .read(messagesProvider(widget.chatId).notifier)
        .send(
          text,
          replyToId: reply?.id,
          replyPreview: replyPreviewText,
          replyToSenderName: replySenderName,
        );

    _scrollToLatest();
  }


  Future<void> _confirmAndSendPhotos(List<PendingPhotoItem> items) async {
    if (items.isEmpty || !mounted) {
      return;
    }
    final chats = ref.read(chatsProvider);
    final recipient =
        chats.where((c) => c.id == widget.chatId).firstOrNull?.name ??
        _details?.name ??
        '';
    final confirmed = await Navigator.of(context).push<List<PendingPhotoItem>>(
      MaterialPageRoute<List<PendingPhotoItem>>(
        builder:
            (_) => PhotoSendPreviewScreen(
              initialPhotos: items,
              recipientName: recipient,
            ),
      ),
    );
    if (confirmed == null || confirmed.isEmpty || !mounted) {
      return;
    }
    for (final item in confirmed) {
      await _sendPhotoBytes(
        item.bytes,
        fileName: item.fileName,
        mimeType: item.mimeType,
        caption: item.caption,
      );
    }
  }

  Future<void> _sendPhotoBytes(
    Uint8List bytes, {
    required String fileName,
    required String mimeType,
    String caption = '',
  }) async {
    if (!_isActiveMember || _blockStatus.isBlocked) {
      return;
    }
    final reply = _replyTo;
    setState(() => _replyTo = null);
    NotificationFeedbackService.instance.playConversationTone(
      ref.read(settingsProvider),
    );
    await ref
        .read(messagesProvider(widget.chatId).notifier)
        .sendImage(
          bytes: bytes,
          fileName: fileName,
          mimeType: mimeType,
          caption: caption,
          replyToId: reply?.id,
          replyPreview: reply?.originalText ?? reply?.text,
        );
    ref.invalidate(storageProvider);
    _scrollToLatest();
  }

  Future<void> _pickPhotoAttachment() async {
    try {
      final picked = await _picker.pickMultiImage(
        maxWidth: 1280,
        maxHeight: 1280,
        imageQuality: 84,
        limit: 5,
      );
      if (picked.isEmpty || !mounted) {
        return;
      }
      final trimmed = picked.take(5).toList();
      if (picked.length > 5) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('You can share up to 5 images at a time.'),
          ),
        );
      }
      final items = <PendingPhotoItem>[];
      for (final photo in trimmed) {
        final bytes = await photo.readAsBytes();
        final lower = photo.name.toLowerCase();
        final mime = lower.endsWith('.png') ? 'image/png' : 'image/jpeg';
        items.add(
          PendingPhotoItem(
            bytes: bytes,
            fileName: photo.name.isEmpty ? 'photo.jpg' : photo.name,
            mimeType: mime,
          ),
        );
      }
      await _confirmAndSendPhotos(items);
    } on PlatformException {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text(AppStrings.photoError)));
      }
    }
  }

  Future<void> _openCameraAttachment() async {
    if (kIsWeb ||
        (defaultTargetPlatform != TargetPlatform.android &&
            defaultTargetPlatform != TargetPlatform.iOS)) {
      final capturedDataUri = await Navigator.of(context).push<String>(
        MaterialPageRoute<String>(builder: (_) => const CameraCaptureScreen()),
      );
      if (capturedDataUri == null || !mounted) {
        return;
      }
      final comma = capturedDataUri.indexOf(',');
      if (comma == -1) {
        return;
      }
      final bytes = base64Decode(capturedDataUri.substring(comma + 1));
      await _confirmAndSendPhotos([
        PendingPhotoItem(
          bytes: bytes,
          fileName: 'camera_${DateTime.now().millisecondsSinceEpoch}.jpg',
          mimeType: 'image/jpeg',
        ),
      ]);
      return;
    }

    try {
      final photo = await _picker.pickImage(
        source: ImageSource.camera,
        maxWidth: 1280,
        maxHeight: 1280,
        imageQuality: 84,
      );
      if (photo == null || !mounted) {
        return;
      }
      final bytes = await photo.readAsBytes();
      await _confirmAndSendPhotos([
        PendingPhotoItem(
          bytes: bytes,
          fileName: photo.name.isEmpty ? 'camera.jpg' : photo.name,
          mimeType: 'image/jpeg',
        ),
      ]);
    } on PlatformException {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text(AppStrings.cameraUnavailable)),
        );
      }
    }
  }

  Future<void> _pickDocumentAttachment() async {
    PickedDocument? picked;
    try {
      picked = await pickDocumentFile();
    } on DocumentTooLargeException {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Document must be 10 MB or smaller.'),
          ),
        );
      }
      return;
    } on DocumentPickerUnsupportedException {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Document picking is not supported on this device.'),
          ),
        );
      }
      return;
    } on PlatformException {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Unable to open document picker.'),
          ),
        );
      }
      return;
    }
    if (!mounted || picked == null) {
      return;
    }
    if (picked.bytes.length > maxDocumentAttachmentBytes) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Document must be 10 MB or smaller.'),
        ),
      );
      return;
    }
    if (!_isActiveMember || _blockStatus.isBlocked) {
      return;
    }
    final reply = _replyTo;
    setState(() => _replyTo = null);
    NotificationFeedbackService.instance.playConversationTone(
      ref.read(settingsProvider),
    );
    await ref
        .read(messagesProvider(widget.chatId).notifier)
        .sendDocument(
          bytes: picked.bytes,
          fileName: picked.fileName,
          mimeType: picked.mimeType,
          replyToId: reply?.id,
          replyPreview: reply?.originalText ?? reply?.text,
        );
    ref.invalidate(storageProvider);
    _scrollToLatest();
  }

  Future<void> _openDocumentFromMessage(Message message) async {
    final url = message.attachmentUrl;
    if (url == null || url.isEmpty) {
      return;
    }
    final ok = await openDocumentAttachment(
      url: url,
      fileName: message.attachmentFileName ?? 'document',
      mimeType: message.attachmentMimeType,
    );
    if (!ok && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Unable to open this document.')),
      );
    }
  }

  Future<void> _handlePhoneNumberChangedTap(Message message) async {
    final actorId = (message.eventActorId ?? '').trim();
    if (actorId.isEmpty) {
      return;
    }
    final rawMetaName = message.eventMetadata['actor_name'];
    final fallbackName = (message.eventActorName ?? '').trim().isNotEmpty
        ? message.eventActorName!.trim()
        : (rawMetaName is String && rawMetaName.trim().isNotEmpty
            ? rawMetaName.trim()
            : '');
    final newPhone = ((message.eventMetadata['new_phone'] as String?) ?? '')
        .trim();
    final formattedNewPhone =
        newPhone.isNotEmpty ? PhoneCountries.formatDisplay(newPhone) : '';

    final repo = ref.read(repositoryProvider);
    ({String name, String phone})? override;
    try {
      override = await repo?.getSavedContactOverride(actorId);
    } catch (_) {
      override = null;
    }
    if (!mounted) {
      return;
    }

    final contacts = ref.read(contactsProvider);
    final contact = contacts.where((c) => c.id == actorId).firstOrNull;
    final chats = ref.read(chatsProvider);
    final existingDirect = chats
        .where((c) => !c.isGroup && c.otherUserId == actorId)
        .firstOrNull;

    final displayName = (override != null && override.name.trim().isNotEmpty)
        ? override.name.trim()
        : ((contact != null && contact.name.trim().isNotEmpty)
            ? contact.name.trim()
            : (existingDirect?.name.trim().isNotEmpty == true
                ? existingDirect!.name.trim()
                : (fallbackName.isNotEmpty
                    ? fallbackName
                    : (formattedNewPhone.isNotEmpty
                        ? formattedNewPhone
                        : 'Contact'))));

    final isSavedContact =
        override != null &&
        (override.name.trim().isNotEmpty || override.phone.trim().isNotEmpty);
    final savedPhoneE164 = override != null && override.phone.trim().isNotEmpty
        ? PhoneCountries.toE164(override.phone)
        : '';
    final newPhoneE164 = newPhone.isNotEmpty ? PhoneCountries.toE164(newPhone) : '';
    final alreadyAdded = isSavedContact &&
        (newPhoneE164.isEmpty || savedPhoneE164 == newPhoneE164);

    final dialogPrompt = alreadyAdded
        ? '$displayName is already added'
        : formattedNewPhone.isNotEmpty
            ? '$displayName changed their phone number to $formattedNewPhone.'
            : '$displayName changed their phone number to a new number.';

    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
        contentPadding: const EdgeInsets.fromLTRB(24, 22, 24, 8),
        actionsPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        content: Text(
          dialogPrompt,
          style: Theme.of(dialogContext).textTheme.bodyMedium?.copyWith(
                color: AppColors.textSecondary,
                height: 1.4,
              ),
        ),
        actions: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            mainAxisSize: MainAxisSize.min,
            children: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('Got it'),
              ),
              if (!alreadyAdded && newPhone.isNotEmpty && repo != null)
                TextButton(
                  onPressed: () async {
                    Navigator.pop(dialogContext);
                    await _saveChangedPhoneContact(
                      actorId: actorId,
                      initialName: displayName,
                      newPhone: newPhone,
                      formattedNewPhone: formattedNewPhone,
                      isUpdate: isSavedContact,
                    );
                  },
                  child: Text(
                    isSavedContact ? 'Update contact' : 'Add to contacts',
                  ),
                ),
              TextButton(
                onPressed: () async {
                  Navigator.pop(dialogContext);
                  var targetChatId = existingDirect?.id;
                  if (targetChatId == null && repo != null) {
                    try {
                      targetChatId = await repo.createDirect(actorId);
                      await ref.read(chatsProvider.notifier).refresh();
                    } catch (_) {}
                  }
                  if (!mounted) {
                    return;
                  }
                  if (targetChatId != null && targetChatId != widget.chatId) {
                    context.push('/chat/${Uri.encodeComponent(targetChatId)}');
                  } else {
                    await _syncConversationState();
                    await ref.read(chatsProvider.notifier).refresh();
                    await ref
                        .read(messagesProvider(widget.chatId).notifier)
                        .reload();
                    _scrollToLatest();
                    if (mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            formattedNewPhone.isNotEmpty
                                ? 'Messaging $displayName ($formattedNewPhone)'
                                : 'Ready to message $displayName',
                          ),
                        ),
                      );
                    }
                  }
                },
                child: Text(
                  'Message new number',
                  style: TextStyle(
                    color: AppColors.primaryDeep,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _saveChangedPhoneContact({
    required String actorId,
    required String initialName,
    required String newPhone,
    required String formattedNewPhone,
    required bool isUpdate,
  }) async {
    final repo = ref.read(repositoryProvider);
    if (repo == null) {
      return;
    }
    String? chosenName = initialName;
    if (!isUpdate) {
      chosenName = await showDialog<String>(
        context: context,
        builder: (_) => _AddPhoneContactDialog(
          initialName: initialName,
          formattedPhone: formattedNewPhone,
        ),
      );
    }
    if (chosenName == null || chosenName.trim().isEmpty || !mounted) {
      return;
    }
    try {
      await repo.saveContactOverride(
        contactUserId: actorId,
        name: chosenName.trim(),
        phone: newPhone,
      );
      await ref.read(contactsProvider.notifier).refresh();
      await ref.read(chatsProvider.notifier).refresh();
      await _syncConversationState();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              isUpdate
                  ? 'Updated ${chosenName.trim()} to $formattedNewPhone.'
                  : 'Added ${chosenName.trim()} ($formattedNewPhone) to contacts.',
            ),
          ),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text(AppStrings.actionFailed)),
        );
      }
    }
  }

  Future<void> _shareContactAttachment() async {
    var contacts = ref.read(contactsProvider);
    if (contacts.isEmpty) {
      await ref.read(contactsProvider.notifier).refresh();
      contacts = ref.read(contactsProvider);
    }
    if (!mounted) {
      return;
    }

    final selected = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder:
          (sheetContext) => SafeArea(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 4, 20, 10),
                  child: Text(
                    'Share contact',
                    style: Theme.of(sheetContext).textTheme.titleMedium
                        ?.copyWith(fontWeight: FontWeight.w700),
                  ),
                ),
                if (contacts.isEmpty)
                  const Padding(
                    padding: EdgeInsets.all(24),
                    child: EmptyState(
                      message: AppStrings.noContacts,
                      icon: Icons.people_outline,
                    ),
                  )
                else
                  Flexible(
                    child: ListView.builder(
                      shrinkWrap: true,
                      itemCount: contacts.length,
                      itemBuilder: (context, index) {
                        final contact = contacts[index];
                        return ListTile(
                          leading: AppAvatar(
                            name: contact.name,
                            photoPath: contact.photoPath,
                            radius: 20,
                          ),
                          title: Text(contact.name),
                          onTap:
                              () => Navigator.pop(
                                sheetContext,
                                '📇 Contact: ${contact.name}',
                              ),
                        );
                      },
                    ),
                  ),
              ],
            ),
          ),
    );

    if (selected != null && selected.isNotEmpty) {
      _sendMessage(selected);
    }
  }

  Future<void> _unblockContact() async {
    final repo = ref.read(repositoryProvider);
    final otherUserId = _blockStatus.otherUserId;
    if (repo == null || otherUserId == null || _unblocking) {
      return;
    }
    setState(() => _unblocking = true);
    try {
      await repo.unblockUser(otherUserId);
      ref.read(chatMembershipTickProvider(widget.chatId).notifier).state++;
      await _syncConversationState();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text(AppStrings.actionFailed)));
      }
    } finally {
      if (mounted) {
        setState(() => _unblocking = false);
      }
    }
  }

  Future<void> _toggleFavourite(bool value) async {
    ref.read(chatsProvider.notifier).setFavouriteLocally(widget.chatId, value);
    final repo = ref.read(repositoryProvider);
    if (repo == null) {
      return;
    }
    try {
      await repo.setFavourite(widget.chatId, value);
      await ref.read(chatsProvider.notifier).refresh();
    } catch (_) {
      // Revert if backend call failed.
      ref
          .read(chatsProvider.notifier)
          .setFavouriteLocally(widget.chatId, !value);
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text(AppStrings.actionFailed)));
      }
    }
  }

  void _showSnack(String message) {
    if (!mounted) {
      return;
    }
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  void _toggleSelect(Message message) {
    if (message.isDeleted) {
      return;
    }
    setState(() {
      if (_selectedIds.contains(message.id)) {
        _selectedIds.remove(message.id);
      } else {
        _selectedIds.add(message.id);
      }
    });
  }

  void _clearSelection() {
    if (_selectedIds.isEmpty) {
      return;
    }
    setState(() => _selectedIds.clear());
  }

  Future<void> _toggleStarSelected(List<Message> selected) async {
    if (selected.isEmpty) {
      return;
    }
    final ids = await LocalPreferences.loadStarredIds();
    final allStarred = selected.every((m) => ids.contains(m.id));
    for (final m in selected) {
      if (allStarred) {
        ids.remove(m.id);
      } else {
        ids.add(m.id);
      }
    }
    await LocalPreferences.saveStarredIds(ids);
    if (mounted) {
      setState(() {
        _starredIds = ids;
        _selectedIds.clear();
      });
      _showSnack(allStarred ? 'Removed from starred.' : 'Added to starred.');
    }
  }

  Future<void> _deleteSelected(List<Message> selected) async {
    if (selected.isEmpty) {
      return;
    }
    final count = selected.length;
    final confirmed =
        await showDialog<bool>(
          context: context,
          builder:
              (dialogContext) => AlertDialog(
                title: Text(
                  count == 1 ? 'Delete message?' : 'Delete $count messages?',
                ),
                content: const Text(
                  'Selected messages will be deleted from your view of this chat.',
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(dialogContext, false),
                    child: const Text(AppStrings.cancel),
                  ),
                  FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: AppColors.error,
                      foregroundColor: Colors.white,
                      minimumSize: const Size(110, 40),
                    ),
                    onPressed: () => Navigator.pop(dialogContext, true),
                    child: const Text('Delete for me'),
                  ),
                ],
              ),
        ) ??
        false;
    if (!confirmed || !mounted) {
      return;
    }

    final cleanup = ref.read(chatCleanupProvider.notifier);
    var unpin = false;
    for (final m in selected) {
      if (m.id == _pinnedMessageId) {
        unpin = true;
      }
      await cleanup.hideMessageForMe(
        widget.chatId,
        messageId: m.id,
        attachmentId: m.attachmentId,
      );
    }
    if (unpin) {
      final repo = ref.read(repositoryProvider);
      final userId = repo?.userId ??
          ref.read(sessionUserIdProvider).valueOrNull;
      _pinSaveInFlight = true;
      try {
        await LocalPreferences.savePinnedMessage(
          widget.chatId,
          null,
          userId: userId,
        );
        if (repo != null && repo.isSignedIn) {
          try {
            await repo.savePinnedMessageState(
              conversationId: widget.chatId,
              messageId: null,
            );
          } catch (_) {}
        }
      } finally {
        _pinSaveInFlight = false;
      }
      ref.read(chatsProvider.notifier).setPinnedMessagePreviewLocally(
            widget.chatId,
            pinnedByName: null,
          );
    }
    ref.invalidate(storageProvider);
    if (mounted) {
      setState(() {
        if (unpin) {
          _pinnedMessageId = null;
        }
        _selectedIds.clear();
      });
    }
  }

  Future<void> _forwardSelected(List<Message> selected) async {
    if (selected.isEmpty || _selectionBusy) {
      return;
    }
    final targetChatId = await pickForwardTargetChat(
      context,
      ref,
      title: 'Forward to',
    );
    if (targetChatId == null || !mounted) {
      return;
    }

    setState(() => _selectionBusy = true);
    var sentCount = 0;
    try {
      final targetNotifier = ref.read(messagesProvider(targetChatId).notifier);
      for (final m in selected) {
        final isImage =
            m.attachmentUrl != null &&
            (m.attachmentMimeType ?? '').startsWith('image/');
        if (isImage) {
          final bytes = await fetchImageBytesFromUrl(m.attachmentUrl!);
          if (bytes != null && bytes.isNotEmpty) {
            final fileName = m.attachmentFileName ?? 'photo.jpg';
            final lower = fileName.toLowerCase();
            final mime = lower.endsWith('.png') ? 'image/png' : 'image/jpeg';
            final caption = m.text.trim() == '📷 Photo' ? '' : m.text.trim();
            await targetNotifier.sendImage(
              bytes: bytes,
              fileName: fileName,
              mimeType: mime,
              caption: caption,
            );
            sentCount++;
          }
        } else {
          final body =
              (m.originalText?.trim().isNotEmpty ?? false)
                  ? m.originalText!.trim()
                  : m.text.trim();
          if (body.isNotEmpty) {
            await targetNotifier.send(body);
            sentCount++;
          }
        }
      }
      ref.invalidate(storageProvider);
      await ref.read(chatsProvider.notifier).refresh();
      if (mounted) {
        setState(() => _selectedIds.clear());
        _showSnack(
          sentCount > 0 ? 'Forwarded ($sentCount).' : AppStrings.actionFailed,
        );
      }
    } catch (_) {
      _showSnack(AppStrings.actionFailed);
    } finally {
      if (mounted) {
        setState(() => _selectionBusy = false);
      }
    }
  }

  Future<void> _copySelected(List<Message> selected) async {
    if (selected.isEmpty) {
      return;
    }
    final text = selected
        .map((m) => m.text.trim())
        .where((t) => t.isNotEmpty)
        .join('\n');
    await Clipboard.setData(ClipboardData(text: text));
    if (mounted) {
      setState(() => _selectedIds.clear());
      _showSnack(
        selected.length == 1
            ? 'Message copied.'
            : '${selected.length} messages copied.',
      );
    }
  }

  Future<void> _togglePinMessage(Message message) async {
    final nextId = _pinnedMessageId == message.id ? null : message.id;
    final nextAt = DateTime.now().toUtc();
    final repo = ref.read(repositoryProvider);
    final userId = repo?.userId ??
        ref.read(sessionUserIdProvider).valueOrNull;
    final myName = (ref.read(profileProvider)?.name ?? '').trim();
    final pinnerName = nextId == null
        ? null
        : (myName.isNotEmpty ? myName : 'You');

    _pinSaveInFlight = true;
    if (mounted) {
      setState(() {
        _pinnedMessageId = nextId;
        if (nextId != null) {
          _pinEvents = [
            ..._pinEvents,
            (
              messageId: nextId,
              pinnedAt: nextAt,
              pinnedById: userId,
              pinnedByName: pinnerName,
            ),
          ];
        }
        _selectedIds.clear();
      });
    }
    if (nextId != null) {
      ref.read(chatsProvider.notifier).setPinnedMessagePreviewLocally(
            widget.chatId,
            pinnedByName: pinnerName,
            pinnedAt: nextAt,
          );
    }
    try {
      await LocalPreferences.savePinnedMessage(
        widget.chatId,
        nextId,
        pinnedAt: nextId == null ? null : nextAt,
        pinnedById: userId,
        pinnedByName: pinnerName,
        userId: userId,
      );
      if (repo != null && repo.isSignedIn) {
        try {
          await repo.savePinnedMessageState(
            conversationId: widget.chatId,
            messageId: nextId,
            pinnedAt: nextAt,
            pinnedByName: pinnerName,
          );
        } catch (_) {}
      }
    } finally {
      _pinSaveInFlight = false;
    }
    if (nextId == null) {
      ref.read(chatsProvider.notifier).setPinnedMessagePreviewLocally(
            widget.chatId,
            pinnedByName: null,
          );
    }
  }

  String _formatReceiptTime(DateTime? dt) {
    if (dt == null) {
      return '—';
    }
    final local = dt.toLocal();
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final date = DateTime(local.year, local.month, local.day);
    final hh = local.hour.toString().padLeft(2, '0');
    final mm = local.minute.toString().padLeft(2, '0');
    final diff = today.difference(date).inDays;
    if (diff == 0) {
      return 'Today, $hh:$mm';
    }
    if (diff == 1) {
      return 'Yesterday, $hh:$mm';
    }
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    return '${local.day} ${months[local.month - 1]}, $hh:$mm';
  }

  Future<void> _showMessageInfoDialog(Message message) async {
    final readTime =
        message.readAt ??
        (message.status == DeliveryStatus.read ? message.createdAt : null);
    final deliveredTime =
        message.deliveredAt ??
        readTime ??
        (message.status == DeliveryStatus.delivered ? message.createdAt : null);
    final imageProvider =
        message.attachmentUrl != null &&
                (message.attachmentMimeType ?? '').startsWith('image/')
            ? AppAvatar.imageProviderFor(message.attachmentUrl)
            : null;
    final hasTextCaption =
        !(message.attachmentUrl != null &&
            (message.text.trim() == '📷 Photo' || message.text.trim().isEmpty));

    await showDialog<void>(
      context: context,
      builder:
          (dialogContext) => AlertDialog(
            title: const Text('Message info'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color:
                        message.isOutgoing
                            ? AppColors.outgoingLight
                            : AppColors.incomingLight,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color:
                          message.isOutgoing
                              ? AppColors.primary.withValues(alpha: 0.18)
                              : AppColors.border,
                    ),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (imageProvider != null)
                        Padding(
                          padding: EdgeInsets.only(
                            bottom: hasTextCaption ? 8 : 0,
                          ),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(10),
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(maxHeight: 160),
                              child: Image(
                                image: imageProvider,
                                fit: BoxFit.cover,
                              ),
                            ),
                          ),
                        ),
                      if (hasTextCaption)
                        Text(
                          message.text,
                          style: Theme.of(dialogContext).textTheme.bodyMedium
                              ?.copyWith(color: AppColors.textPrimary),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                _ReceiptTimeRow(
                  icon: Icons.done_all,
                  iconColor:
                      readTime != null
                          ? AppColors.primary
                          : AppColors.textSecondary,
                  label: 'Read',
                  timeText: _formatReceiptTime(readTime),
                ),
                const Divider(height: 18),
                _ReceiptTimeRow(
                  icon: Icons.done_all,
                  iconColor: AppColors.textSecondary,
                  label: 'Delivered',
                  timeText: _formatReceiptTime(deliveredTime),
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('Close'),
              ),
            ],
          ),
    );
    if (mounted) {
      setState(() => _selectedIds.clear());
    }
  }

  void _jumpToMessage(String messageId, List<Message> messages) {
    final index = messages.indexWhere((m) => m.id == messageId);
    if (index == -1) {
      return;
    }
    setState(() => _highlightedMessageId = messageId);
    final keyContext = _messageKeys[messageId]?.currentContext;
    if (keyContext != null) {
      Scrollable.ensureVisible(
        keyContext,
        duration: const Duration(milliseconds: 280),
        curve: Curves.easeOutCubic,
        alignment: 0.4,
      );
    } else if (_scrollController.hasClients) {
      final reverseIndex = messages.length - 1 - index;
      final estimatedOffset = (reverseIndex * 88.0).clamp(
        0.0,
        _scrollController.position.maxScrollExtent,
      );
      _scrollController
          .animateTo(
            estimatedOffset,
            duration: const Duration(milliseconds: 260),
            curve: Curves.easeOutCubic,
          )
          .then((_) {
            if (!mounted) {
              return;
            }
            final ctx = _messageKeys[messageId]?.currentContext;
            if (ctx != null && ctx.mounted) {
              Scrollable.ensureVisible(
                ctx,
                duration: const Duration(milliseconds: 200),
                curve: Curves.easeOutCubic,
                alignment: 0.4,
              );
            }
          });
    }
    Future.delayed(const Duration(seconds: 2), () {
      if (mounted && _highlightedMessageId == messageId) {
        setState(() => _highlightedMessageId = null);
      }
    });
  }

  Future<void> _openPhotoGalleryFromMessage(
    Message tapped,
    List<Message> allMessages,
    String chatName,
  ) async {
    final photoMessages =
        allMessages
            .where(
              (m) =>
                  !m.isDeleted &&
                  m.attachmentUrl != null &&
                  (m.attachmentMimeType ?? '').startsWith('image/'),
            )
            .toList();
    if (photoMessages.isEmpty) {
      return;
    }
    final initialIdx = photoMessages.indexWhere((m) => m.id == tapped.id);
    final viewerItems = [
      for (final m in photoMessages)
        PhotoViewerItem(
          imageUrl: m.attachmentUrl!,
          fileName: m.attachmentFileName ?? 'photo.jpg',
          senderName:
              m.isOutgoing ? AppStrings.you : (m.senderName ?? chatName),
          sentAt: m.createdAt,
          chatId: widget.chatId,
          messageId: m.id,
          attachmentId: m.attachmentId,
          onShowInChat: () => _jumpToMessage(m.id, allMessages),
          onQuickReply:
              (!_isActiveMember || _blockStatus.isBlocked)
                  ? null
                  : (text) {
                    _replyTo = m;
                    _sendMessage(text);
                  },
        ),
    ];
    await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder:
            (_) => PhotoViewerScreen(
              items: viewerItems,
              initialIndex: initialIdx < 0 ? 0 : initialIdx,
            ),
      ),
    );
    await _loadLocalMessageStates();
  }

  PreferredSizeWidget _buildSelectionAppBar(List<Message> selected) {
    final allStarred =
        selected.isNotEmpty &&
        selected.every((m) => _starredIds.contains(m.id));
    final single = selected.length == 1 ? selected.first : null;
    final canReply =
        single != null &&
        _isActiveMember &&
        !_blockStatus.isBlocked &&
        single.status != DeliveryStatus.sending &&
        single.status != DeliveryStatus.failed;
    final isSinglePinned = single != null && single.id == _pinnedMessageId;

    return AppBar(
      leading: IconButton(
        tooltip: AppStrings.clearSelection,
        onPressed: _clearSelection,
        icon: const Icon(Icons.arrow_back),
      ),
      title: Text('${selected.length}'),
      actions: [
        if (canReply)
          IconButton(
            tooltip: AppStrings.reply,
            onPressed:
                _selectionBusy
                    ? null
                    : () {
                      setState(() {
                        _replyTo = single;
                        _selectedIds.clear();
                      });
                    },
            icon: const Icon(Icons.reply),
          ),
        IconButton(
          tooltip: allStarred ? 'Unstar' : 'Star',
          onPressed:
              _selectionBusy ? null : () => _toggleStarSelected(selected),
          icon: Icon(allStarred ? Icons.star : Icons.star_border),
        ),
        IconButton(
          tooltip: AppStrings.delete,
          onPressed: _selectionBusy ? null : () => _deleteSelected(selected),
          icon: const Icon(Icons.delete_outline),
        ),
        IconButton(
          tooltip: 'Forward',
          onPressed: _selectionBusy ? null : () => _forwardSelected(selected),
          icon: const Icon(Icons.shortcut),
        ),
        PopupMenuButton<_SelectionMenuAction>(
          tooltip: 'More options',
          onSelected: (action) {
            switch (action) {
              case _SelectionMenuAction.info:
                if (single != null) {
                  _showMessageInfoDialog(single);
                }
              case _SelectionMenuAction.copy:
                _copySelected(selected);
              case _SelectionMenuAction.pin:
                if (single != null) {
                  _togglePinMessage(single);
                }
            }
          },
          itemBuilder:
              (context) => [
                if (single != null)
                  const PopupMenuItem(
                    value: _SelectionMenuAction.info,
                    child: ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(Icons.info_outline),
                      title: Text('Info'),
                    ),
                  ),
                const PopupMenuItem(
                  value: _SelectionMenuAction.copy,
                  child: ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(Icons.copy_outlined),
                    title: Text('Copy'),
                  ),
                ),
                if (single != null)
                  PopupMenuItem(
                    value: _SelectionMenuAction.pin,
                    child: ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(
                        isSinglePinned
                            ? Icons.push_pin
                            : Icons.push_pin_outlined,
                      ),
                      title: Text(isSinglePinned ? 'Unpin' : 'Pin'),
                    ),
                  ),
              ],
        ),
      ],
    );
  }

  Future<void> _report(Message message) async {
    final repo = ref.read(repositoryProvider);
    final translationId = message.translationId;
    if (repo == null || translationId == null) {
      return;
    }
    final controller = TextEditingController();
    final rating = await showDialog<int>(
      context: context,
      builder:
          (context) => AlertDialog(
            title: const Text(AppStrings.reportTranslation),
            content: TextField(
              controller: controller,
              maxLines: 3,
              decoration: const InputDecoration(
                labelText: AppStrings.correctedTranslation,
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text(AppStrings.cancel),
              ),
              IconButton(
                tooltip: 'Bad translation',
                onPressed: () => Navigator.pop(context, 1),
                icon: const Icon(Icons.thumb_down_outlined),
              ),
              IconButton(
                tooltip: 'Good translation',
                onPressed: () => Navigator.pop(context, 5),
                icon: const Icon(Icons.thumb_up_outlined),
              ),
            ],
          ),
    );
    final correction = controller.text.trim();
    controller.dispose();
    if (rating == null) {
      return;
    }
    try {
      await repo.submitFeedback(
        translationId: translationId,
        rating: rating,
        correctedTranslation: correction,
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text(AppStrings.feedbackThanks)),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text(AppStrings.actionFailed)));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final chats = ref.watch(chatsProvider);
    final matching = chats.where((item) => item.id == widget.chatId);
    final chat = matching.isEmpty ? null : matching.first;
    final profile = ref.watch(profileProvider);
    final notifier = ref.read(messagesProvider(widget.chatId).notifier);
    final messages = ref.watch(messagesProvider(widget.chatId));
    final settings = ref.watch(settingsProvider);
    final isTyping = ref.watch(typingProvider(widget.chatId));
    final chatOverrideLangCode =
        ref.watch(chatLanguageProvider(widget.chatId)).valueOrNull;
    final effectiveLanguage =
        AppLanguages.byCode(chatOverrideLangCode) ?? profile?.preferredLanguage;
    final language = effectiveLanguage?.nativeName ?? AppStrings.languageLabel;
    final isGroup = chat?.isGroup ?? _details?.isGroup ?? false;
    final chatName = (chat?.name ?? '').trim().isNotEmpty
        ? chat!.name
        : ((_details?.name ?? '').trim().isNotEmpty
            ? _details!.name
            : (_directContactInfo?.name ?? ''));
    final chatPhoto =
        chat?.photoPath ?? _details?.avatarUrl ?? _directContactInfo?.avatarUrl;
    final currentUserId = ref.watch(sessionUserIdProvider).valueOrNull ??
        ref.watch(repositoryProvider)?.userId;
    final rawPeerPhone = !isGroup
        ? ((chat?.otherUserPhone ?? '').trim().isNotEmpty
            ? chat!.otherUserPhone!.trim()
            : ((_directContactInfo?.phone ?? '').trim().isNotEmpty
                ? _directContactInfo!.phone!.trim()
                : ((_directContactInfo?.profilePhone ?? '').trim().isNotEmpty
                    ? _directContactInfo!.profilePhone!.trim()
                    : (messages
                            .where(
                              (m) =>
                                  !m.isOutgoing &&
                                  (m.senderPhone ?? '').trim().isNotEmpty,
                            )
                            .map((m) => m.senderPhone!.trim())
                            .firstOrNull ??
                        ''))))
        : '';
    final formattedPeerPhone =
        rawPeerPhone.isEmpty ? '' : PhoneCountries.formatDisplay(rawPeerPhone);
    final groupMembers =
        isGroup
            ? (ref.watch(groupMembersProvider(widget.chatId)).valueOrNull ??
                const <GroupMember>[])
            : const <GroupMember>[];
    final mentionNames = isGroup
        ? <String>[
            if ((profile?.name ?? '').trim().isNotEmpty) profile!.name.trim(),
            for (final m in groupMembers)
              if (m.name.trim().isNotEmpty) m.name.trim(),
          ]
        : const <String>[];
    final mentionCandidates = isGroup
        ? <MentionCandidate>[
            const MentionCandidate(
              id: '__all__',
              name: 'all',
              subtitle: 'Mention all members in this chat',
              isAll: true,
            ),
            for (final m in groupMembers)
              if (m.userId != currentUserId && m.name.trim().isNotEmpty)
                MentionCandidate(
                  id: m.userId,
                  name: m.name.trim(),
                  subtitle: (m.phone ?? '').trim().isNotEmpty
                      ? PhoneCountries.formatDisplay(m.phone!)
                      : AppLanguages.byCode(m.preferredLanguage)?.nativeName,
                  photoPath: m.avatarUrl,
                ),
          ]
        : const <MentionCandidate>[];
    final headerSubtitle =
        isGroup
            ? _buildGroupHeaderSubtitle(
              members: groupMembers,
              messages: messages,
              currentUserId: currentUserId,
              currentUserName: profile?.name,
            )
            : (formattedPeerPhone.isNotEmpty ? formattedPeerPhone : null);
    final showLoadEarlier = notifier.hasMore && messages.isNotEmpty;
    final headerCount = showLoadEarlier ? 1 : 0;
    final visibleIds =
        messages.where((m) => !m.isDeleted).map((m) => m.id).toSet();
    final selectedMessages =
        messages
            .where(
              (m) => _selectedIds.contains(m.id) && visibleIds.contains(m.id),
            )
            .toList();
    final inSelectionMode = selectedMessages.isNotEmpty;
    final pinnedMessage =
        _pinnedMessageId == null
            ? null
            : messages
                .where((m) => m.id == _pinnedMessageId && !m.isDeleted)
                .firstOrNull;
    final pinPillsAfterIndex = <int, List<ChatPinEvent>>{};
    if (messages.isNotEmpty) {
      for (final event in _pinEvents) {
        if (!visibleIds.contains(event.messageId)) {
          continue;
        }
        final pinAt = event.pinnedAt;
        var afterIdx = -1;
        if (pinAt == null) {
          afterIdx = messages.length - 1;
        } else {
          for (var idx = 0; idx < messages.length; idx++) {
            final created = messages[idx].createdAt?.toUtc();
            if (created == null || !created.isAfter(pinAt)) {
              afterIdx = idx;
            }
          }
          if (afterIdx < 0) {
            afterIdx = messages.indexWhere((m) => m.id == event.messageId);
          }
        }
        if (afterIdx >= 0) {
          pinPillsAfterIndex
              .putIfAbsent(afterIdx, () => <ChatPinEvent>[])
              .add(event);
        }
      }
    }
    ref.listen(chatsProvider, (_, _) => _syncConversationState());
    ref.listen(
      chatMembershipTickProvider(widget.chatId),
      (_, _) => _syncConversationState(),
    );

    final hasChatMessages = messages.any((m) => !m.isSystemEvent) ||
        (chat?.lastMessageAt != null &&
            (chat?.lastMessage ?? '').trim().isNotEmpty);

    return PopScope(
      canPop: !inSelectionMode,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && inSelectionMode) {
          _clearSelection();
        }
      },
      child: Scaffold(
        backgroundColor: AppColors.chatBackground,
        appBar:
            inSelectionMode
                ? _buildSelectionAppBar(selectedMessages)
                : ChatAppBar(
                  name: chatName,
                  subtitle: headerSubtitle,
                  photoPath: chatPhoto,
                  isFavourite: chat?.isFavourite ?? false,
                  isGroup: isGroup,
                  onFavouriteChanged: _toggleFavourite,
                  onTitleTap: () async {
                    final target =
                        isGroup ? RouteNames.groupInfo : RouteNames.contactInfo;
                    await context.push(
                      target.replaceFirst(
                        ':id',
                        Uri.encodeComponent(widget.chatId),
                      ),
                    );
                    await _syncConversationState();
                    await _loadLocalMessageStates();
                    await ref
                        .read(messagesProvider(widget.chatId).notifier)
                        .reload();
                  },
                ),
        body: Column(
          children: [
            if (_selectionBusy) const LinearProgressIndicator(),
            if (pinnedMessage != null)
              _PinnedMessageBanner(
                message: pinnedMessage,
                onTap: () => _jumpToMessage(pinnedMessage.id, messages),
                onUnpin: () => _togglePinMessage(pinnedMessage),
              ),
            Expanded(
              child: messages.isEmpty && !isTyping
                  ? (notifier.isLoading
                      ? const Center(
                          child: SizedBox(
                            width: 28,
                            height: 28,
                            child: CircularProgressIndicator(
                              strokeWidth: 2.5,
                              color: AppColors.primary,
                            ),
                          ),
                        )
                      : const EmptyState(
                          message: AppStrings.noMessages,
                          icon: Icons.chat_bubble_outline,
                        ))
                  : Stack(
                      children: [
                        ListView.builder(
                          reverse: true,
                          controller: _scrollController,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 10,
                          ),
                          itemCount:
                              headerCount + messages.length + (isTyping ? 1 : 0),
                          itemBuilder: (context, index) {
                        var cursor = index;

                        if (isTyping) {
                          if (cursor == 0) {
                            return const TypingIndicator();
                          }
                          cursor -= 1;
                        }

                        if (showLoadEarlier && cursor == messages.length) {
                          return TextButton(
                            onPressed: notifier.loadOlder,
                            child: const Text(AppStrings.loadEarlier),
                          );
                        }

                        final i = messages.length - 1 - cursor;
                        final message = messages[i];
                        final previous = i > 0 ? messages[i - 1] : null;

                        final msgDate = message.createdAt?.toLocal();
                        final prevDate = previous?.createdAt?.toLocal();

                        final showDatePill = msgDate != null &&
                            (prevDate == null ||
                                msgDate.year != prevDate.year ||
                                msgDate.month != prevDate.month ||
                                msgDate.day != prevDate.day);

                        final sameSenderAsPrevious = previous != null &&
                            !previous.isSystemEvent &&
                            !message.isSystemEvent &&
                            !showDatePill &&
                            !previous.isOutgoing &&
                            !message.isOutgoing &&
                            ((message.senderId != null &&
                                    previous.senderId != null)
                                ? message.senderId == previous.senderId
                                : (message.senderName?.isNotEmpty ?? false) &&
                                    message.senderName ==
                                        previous.senderName);

                        final showSenderHeader = isGroup &&
                            !message.isSystemEvent &&
                            !message.isOutgoing &&
                            !sameSenderAsPrevious;

                        final Widget bubble;

                        if (message.isSystemEvent) {
                          if (message.eventType == 'phone_number_changed' &&
                              message.eventActorId != null &&
                              message.eventActorId == currentUserId) {
                            bubble = const SizedBox.shrink();
                          } else {
                            bubble = SystemEventBubble(
                              key: ValueKey('event:${message.id}'),
                              message: message,
                              currentUserId: currentUserId,
                              compactMode: settings.compactMode,
                              onTap: message.eventType == 'phone_number_changed' &&
                                      message.eventActorId != null &&
                                      message.eventActorId != currentUserId
                                  ? () => _handlePhoneNumberChangedTap(message)
                                  : null,
                            );
                          }
                        } else {
                          final messageKey = _messageKeys.putIfAbsent(
                            message.id,
                            () => GlobalKey(
                              debugLabel: 'msg_${message.id}',
                            ),
                          );

                          bubble = MessageBubble(
                            key: messageKey,
                            message: message,
                            conversationId: widget.chatId,
                            isGroup: isGroup,
                            showSenderAvatar: showSenderHeader,
                            showSenderName: showSenderHeader,
                            showOriginalByDefault:
                                settings.showOriginalByDefault,
                            fontSize: settings.fontSize.fontSize,
                            showTimestamps: settings.showTimestamps,
                            showTranslationLabels:
                                settings.showTranslationLabels,
                            compactMode: settings.compactMode,
                            selectionMode: inSelectionMode,
                            isSelected: _selectedIds.contains(message.id),
                            isStarred: _starredIds.contains(message.id),
                            isPinned: _pinnedMessageId == message.id,
                            isHighlighted:
                                _highlightedMessageId == message.id,
                            mentionNames: mentionNames,
                            currentUserName: profile?.name,
                            onTap: () => _toggleSelect(message),
                            onLongPress: () => _toggleSelect(message),
                            onReplyTap: message.replyToId == null
                                ? null
                                : () => _jumpToMessage(
                                      message.replyToId!,
                                      messages,
                                    ),
                            onReply: !_isActiveMember ||
                                    _blockStatus.isBlocked ||
                                    message.status ==
                                        DeliveryStatus.sending ||
                                    message.status == DeliveryStatus.failed
                                ? null
                                : () => setState(
                                      () => _replyTo = message,
                                    ),
                            onReport: () => _report(message),
                            onRetryTranslation:
                                message.translationId == null
                                    ? null
                                    : () async {
                                        await ref
                                            .read(repositoryProvider)
                                            ?.retryTranslation(
                                              message.translationId!,
                                            );
                                        await notifier.reload();
                                      },
                            onRetrySend: () =>
                                notifier.retrySend(message.id),
                            onTapSender: (isGroup &&
                                    !message.isOutgoing &&
                                    message.senderId != null)
                                ? () => _openSenderInfo(message)
                                : null,
                            onOpenPhoto: message.attachmentUrl == null
                                ? null
                                : () => _openPhotoGalleryFromMessage(
                                      message,
                                      messages,
                                      chatName,
                                    ),
                            onOpenDocument: message.attachmentUrl == null ||
                                    (message.attachmentMimeType ?? '')
                                        .startsWith('image/')
                                ? null
                                : () => _openDocumentFromMessage(message),
                          );
                        }

                        final pinEventsHere =
                            pinPillsAfterIndex[i] ?? const <ChatPinEvent>[];

                        if (!showDatePill && pinEventsHere.isEmpty) {
                          return bubble;
                        }

                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (showDatePill)
                              _DateSeparatorPill(
                                label: _formatDateHeader(msgDate),
                              ),
                            bubble,
                            for (final pinEvent in pinEventsHere)
                              _PinnedEventPill(
                                label: (pinEvent.pinnedById != null &&
                                            pinEvent.pinnedById ==
                                                currentUserId) ||
                                        (pinEvent.pinnedByName ?? '')
                                            .trim()
                                            .isEmpty
                                    ? 'You pinned a message.'
                                    : '${pinEvent.pinnedByName!.trim()} pinned a message.',
                                onTap: () => _jumpToMessage(
                                  pinEvent.messageId,
                                  messages,
                                ),
                              ),
                          ],
                        );
                      },
                    ),
                        if (_showScrollToBottom)
                          Positioned(
                            right: 12,
                            bottom: 12,
                            child: FloatingActionButton.small(
                              heroTag: 'scrollToBottom_${widget.chatId}',
                              onPressed: _scrollToLatest,
                              backgroundColor: AppColors.mainSurface,
                              foregroundColor: AppColors.primary,
                              child: const Icon(Icons.keyboard_arrow_down),
                            ),
                          ),
                      ],
                    ),
            ),
            if (!hasChatMessages) ...[
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                child: Text(
                  AppStrings.messagesShownIn.replaceFirst('{language}', language),
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: AppColors.textSecondary,
                  ),
                  textAlign: TextAlign.center,
                ),
              ),
              _ChatPrivacyReminderRow(
                onTap: _showPrivacyReminderSheet,
              ),
            ],
            if (_replyTo != null &&
              _isActiveMember &&
              !_blockStatus.isBlocked)
            _ReplyComposerBanner(
              message: _replyTo!,
              onCancel: () => setState(() => _replyTo = null),
            ),
            if (isGroup && !_isActiveMember)
              SafeArea(
                top: false,
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 14,
                  ),
                  color: Theme.of(context).colorScheme.surfaceContainerHighest,
                  child: Text(
                    AppStrings.leftGroupNotice,
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                ),
              )
            else if (!isGroup && _blockStatus.isBlocked)
              SafeArea(
                top: false,
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 12,
                  ),
                  color: AppColors.secondarySurface,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const Icon(
                        Icons.block,
                        size: 18,
                        color: AppColors.textSecondary,
                      ),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Text(
                          _blockStatus.blockedByMe
                              ? AppStrings.youBlockedContact
                              : AppStrings.blockedByOtherNotice,
                          textAlign: TextAlign.center,
                          style: Theme.of(context).textTheme.bodyMedium
                              ?.copyWith(color: AppColors.textSecondary),
                        ),
                      ),
                      if (_blockStatus.blockedByMe) ...[
                        const SizedBox(width: 10),
                        TextButton(
                          onPressed: _unblocking ? null : _unblockContact,
                          child: const Text(AppStrings.unblock),
                        ),
                      ],
                    ],
                  ),
                ),
              )
            else ...[
              VoiceSnippetPanel(
                conversationId: widget.chatId,
                onConfirmSend: _sendMessage,
              ),
              MessageComposer(
                onSend: _sendMessage,
                mentionCandidates: mentionCandidates,
                isRecording:
                    ref.watch(voiceSnippetProvider).status ==
                    VoiceSnippetStatus.recording,
                onPickPhoto: _pickPhotoAttachment,
                onOpenCamera: _openCameraAttachment,
                onPickDocument: _pickDocumentAttachment,
                onShareContact: _shareContactAttachment,
                onVoiceTap: () {
                  final voice = ref.read(voiceSnippetProvider);
                  final voiceNotifier = ref.read(voiceSnippetProvider.notifier);
                  if (voice.status == VoiceSnippetStatus.recording) {
                    voiceNotifier.stopAndProcess();
                  } else {
                    voiceNotifier.startRecording(conversationId: widget.chatId);
                  }
                },
              ),
            ],
          ],
        ),
      ),
    );
  }

  void _showPrivacyReminderSheet() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      backgroundColor: isDark ? AppColors.darkSurface : AppColors.mainSurface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: isDark
                      ? AppColors.darkPrimary.withValues(alpha: 0.18)
                      : AppColors.secondarySurface,
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  Icons.shield_outlined,
                  size: 22,
                  color: isDark ? AppColors.darkPrimary : AppColors.primary,
                ),
              ),
              const SizedBox(height: 12),
              Text(
                AppStrings.chatPrivacyReminderTitle,
                style: Theme.of(sheetContext).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: isDark ? Colors.white : AppColors.textPrimary,
                    ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),
              Text(
                AppStrings.chatPrivacyReminder,
                style: Theme.of(sheetContext).textTheme.bodyMedium?.copyWith(
                      color: isDark ? Colors.white70 : AppColors.textSecondary,
                      height: 1.4,
                    ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 18),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: () => Navigator.pop(sheetContext),
                  child: const Text('Got it'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

String _buildGroupHeaderSubtitle({
  required List<GroupMember> members,
  required List<Message> messages,
  required String? currentUserId,
  required String? currentUserName,
}) {
  final names = <String>[];
  var includesYou = false;
  if (members.isNotEmpty) {
    for (final member in members) {
      if (currentUserId != null && member.userId == currentUserId) {
        includesYou = true;
        continue;
      }
      final trimmed = member.name.trim();
      if (trimmed.isNotEmpty && !names.contains(trimmed)) {
        names.add(trimmed);
      }
    }
    names.sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    if (includesYou) {
      names.add(AppStrings.you);
    }
  } else if (messages.isNotEmpty) {
    final seenKeys = <String>{};
    for (final msg in messages) {
      if (msg.isOutgoing) {
        includesYou = true;
        continue;
      }
      final label = (msg.senderName ?? msg.senderPhone ?? '').trim();
      final key = msg.senderId ?? label;
      if (label.isNotEmpty && seenKeys.add(key) && !names.contains(label)) {
        names.add(label);
      }
    }
    if (includesYou ||
        (currentUserName != null && currentUserName.trim().isNotEmpty)) {
      names.add(AppStrings.you);
    }
  }
  if (names.isEmpty) {
    return AppStrings.groupChatSubtitle;
  }
  const maxListed = 25;
  if (names.length > maxListed) {
    return '${names.take(maxListed).join(', ')}, ...';
  }
  return names.join(', ');
}


String _formatDateHeader(DateTime localDate) {
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final target = DateTime(localDate.year, localDate.month, localDate.day);
  final diff = today.difference(target).inDays;

  if (diff == 0) return 'Today';
  if (diff == 1) return 'Yesterday';

  if (diff > 1 && diff < 7) {
    const weekdays = [
      'Monday',
      'Tuesday',
      'Wednesday',
      'Thursday',
      'Friday',
      'Saturday',
      'Sunday',
    ];
    return weekdays[target.weekday - 1];
  }

  const months = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];

  final day = target.day.toString().padLeft(2, '0');
  return '$day ${months[target.month - 1]} ${target.year}';
}

class _ChatPrivacyReminderRow extends StatelessWidget {
  const _ChatPrivacyReminderRow({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final iconColor = isDark ? AppColors.darkPrimary : AppColors.primary;
    final textColor = isDark ? Colors.white70 : AppColors.textSecondary;

    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Center(
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: onTap,
              borderRadius: BorderRadius.circular(14),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.shield_outlined,
                      size: 14,
                      color: iconColor,
                    ),
                    const SizedBox(width: 5),
                    Text(
                      AppStrings.chatPrivacyReminderTitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                            color: textColor,
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                          ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _PinnedEventPill extends StatelessWidget {
  const _PinnedEventPill({
    required this.onTap,
    this.label = 'You pinned a message.',
  });

  final VoidCallback onTap;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Center(
        child: Material(
          color: AppColors.mainSurface.withValues(alpha: 0.94),
          borderRadius: BorderRadius.circular(12),
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(12),
            child: Container(
              padding: const EdgeInsets.symmetric(
                horizontal: 14,
                vertical: 6,
              ),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppColors.border),
              ),
              child: Text(
                label,
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  color: AppColors.textSecondary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _DateSeparatorPill extends StatelessWidget {
  const _DateSeparatorPill({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Center(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
          decoration: BoxDecoration(
            color: AppColors.mainSurface.withValues(alpha: 0.92),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: AppColors.border),
          ),
          child: Text(
            label,
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: AppColors.textSecondary,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ),
    );
  }
}

class _ReceiptTimeRow extends StatelessWidget {
  const _ReceiptTimeRow({
    required this.icon,
    required this.iconColor,
    required this.label,
    required this.timeText,
  });

  final IconData icon;
  final Color iconColor;
  final String label;
  final String timeText;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon, size: 18, color: iconColor),
        const SizedBox(width: 10),
        Text(
          label,
          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
            fontWeight: FontWeight.w600,
            color: AppColors.textPrimary,
          ),
        ),
        const Spacer(),
        Text(
          timeText,
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
            color: AppColors.textSecondary,
          ),
        ),
      ],
    );
  }
}

class _ReplyComposerBanner extends StatelessWidget {
  const _ReplyComposerBanner({
    required this.message,
    required this.onCancel,
  });

  final Message message;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    final senderLabel = message.isOutgoing
        ? AppStrings.you
        : ((message.senderName?.trim().isNotEmpty ?? false)
            ? message.senderName!.trim()
            : (message.senderPhone?.trim().isNotEmpty ?? false)
                ? message.senderPhone!.trim()
                : AppStrings.replyingTo);

    final body = message.text.isNotEmpty
        ? message.text
        : (message.originalText ?? '');

    return Container(
      decoration: const BoxDecoration(
        color: AppColors.mainSurface,
        border: Border(top: BorderSide(color: AppColors.border)),
      ),
      padding: const EdgeInsets.fromLTRB(12, 8, 6, 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Container(
              padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
              decoration: BoxDecoration(
                color: AppColors.secondarySurface,
                borderRadius: BorderRadius.circular(10),
                border: const Border(
                  left: BorderSide(color: AppColors.primary, width: 3.5),
                ),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    senderLabel,
                    style: Theme.of(context).textTheme.labelMedium?.copyWith(
                      color: AppColors.primaryDeep,
                      fontWeight: FontWeight.w700,
                      fontSize: 12.5,
                    ),
                  ),
                  if (body.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxHeight: 110),
                      child: SingleChildScrollView(
                        child: Text(
                          body,
                          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color: AppColors.textPrimary.withValues(alpha: 0.88),
                            fontSize: 13,
                            height: 1.32,
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          IconButton(
            tooltip: AppStrings.cancel,
            onPressed: onCancel,
            icon: const Icon(Icons.close, color: AppColors.textSecondary),
          ),
        ],
      ),
    );
  }
}

class _AddPhoneContactDialog extends StatefulWidget {
  const _AddPhoneContactDialog({
    required this.initialName,
    required this.formattedPhone,
  });

  final String initialName;
  final String formattedPhone;

  @override
  State<_AddPhoneContactDialog> createState() => _AddPhoneContactDialogState();
}

class _AddPhoneContactDialogState extends State<_AddPhoneContactDialog> {
  late final TextEditingController _controller =
      TextEditingController(text: widget.initialName);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: AppColors.mainSurface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      titlePadding: const EdgeInsets.fromLTRB(24, 22, 24, 14),
      contentPadding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
      actionsPadding: const EdgeInsets.fromLTRB(16, 6, 20, 16),
      title: Text(
        'Add contact',
        style: Theme.of(context).textTheme.titleLarge?.copyWith(
              fontSize: 20,
              fontWeight: FontWeight.w500,
              color: AppColors.textPrimary,
            ),
      ),
      content: SizedBox(
        width: 300,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: _controller,
              decoration: const InputDecoration(
                labelText: AppStrings.name,
                isDense: true,
              ),
              autofocus: true,
            ),
            if (widget.formattedPhone.isNotEmpty) ...[
              const SizedBox(height: 10),
              Text(
                widget.formattedPhone,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: AppColors.textSecondary,
                    ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text(
            AppStrings.cancel,
            style: TextStyle(
              color: AppColors.primary,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        TextButton(
          onPressed: () {
            final v = _controller.text.trim();
            Navigator.pop(context, v.isEmpty ? widget.initialName : v);
          },
          child: const Text(
            AppStrings.save,
            style: TextStyle(
              color: AppColors.primary,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    );
  }
}

class _PinnedMessageBanner extends StatelessWidget {
  const _PinnedMessageBanner({
    required this.message,
    required this.onTap,
    required this.onUnpin,
  });

  final Message message;
  final VoidCallback onTap;
  final VoidCallback onUnpin;

  Widget _buildThumbnail(String url) {
    Widget img;
    if (url.startsWith('data:')) {
      final comma = url.indexOf(',');
      if (comma != -1) {
        img = Image.memory(
          base64Decode(url.substring(comma + 1)),
          width: 40,
          height: 40,
          fit: BoxFit.cover,
          errorBuilder: (_, __, ___) => const Icon(
            Icons.photo_outlined,
            size: 20,
            color: AppColors.textSecondary,
          ),
        );
      } else {
        img = const Icon(
          Icons.photo_outlined,
          size: 20,
          color: AppColors.textSecondary,
        );
      }
    } else {
      img = Image.network(
        url,
        width: 40,
        height: 40,
        fit: BoxFit.cover,
        errorBuilder: (_, __, ___) => const Icon(
          Icons.photo_outlined,
          size: 20,
          color: AppColors.textSecondary,
        ),
      );
    }

    return ClipRRect(
      borderRadius: BorderRadius.circular(6),
      child: SizedBox(
        width: 40,
        height: 40,
        child: img,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final mime = (message.attachmentMimeType ?? '').toLowerCase();
    final isImage =
        message.attachmentUrl != null && mime.startsWith('image/');
    final isDocument = message.attachmentUrl != null && !isImage;
    final rawText = message.text.trim();
    final displayText = isImage
        ? (rawText.isEmpty || rawText == '📷 Photo' ? 'Photo' : rawText)
        : (isDocument
            ? ((message.attachmentFileName ?? '').trim().isNotEmpty
                ? message.attachmentFileName!.trim()
                : 'Document')
            : message.text);

    return Material(
      color: AppColors.mainSurface,
      child: InkWell(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.fromLTRB(12, 8, 6, 8),
          decoration: const BoxDecoration(
            border: Border(
              bottom: BorderSide(color: AppColors.border),
            ),
          ),
          child: Row(
            children: [
              Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  color: AppColors.secondarySurface,
                  borderRadius: BorderRadius.circular(16),
                ),
                alignment: Alignment.center,
                child: const Icon(
                  Icons.push_pin_outlined,
                  size: 18,
                  color: AppColors.primary,
                ),
              ),
              const SizedBox(width: 10),
              if (isImage) ...[
                const Icon(
                  Icons.photo_outlined,
                  size: 16,
                  color: AppColors.textSecondary,
                ),
                const SizedBox(width: 5),
              ] else if (isDocument) ...[
                const Icon(
                  Icons.description_outlined,
                  size: 16,
                  color: AppColors.textSecondary,
                ),
                const SizedBox(width: 5),
              ],
              Expanded(
                child: Text(
                  displayText,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        fontSize: 13.5,
                        color: AppColors.textPrimary,
                      ),
                ),
              ),
              if (isImage && message.attachmentUrl != null) ...[
                const SizedBox(width: 8),
                _buildThumbnail(message.attachmentUrl!),
              ],
              IconButton(
                tooltip: 'Unpin',
                visualDensity: VisualDensity.compact,
                onPressed: onUnpin,
                icon: const Icon(
                  Icons.close,
                  size: 18,
                  color: AppColors.textSecondary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

