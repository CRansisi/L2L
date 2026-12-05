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
import '../../core/utils/notification_feedback_service.dart';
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
import 'message_bubble.dart';
import 'message_composer.dart';
import 'photo_send_preview_screen.dart';
import 'photo_viewer_screen.dart';
import 'typing_indicator.dart';
import 'voice_snippet_panel.dart';

class ChatScreen extends ConsumerStatefulWidget {
  const ChatScreen({required this.chatId, super.key});

  final String chatId;

  @override
  ConsumerState<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends ConsumerState<ChatScreen> {
  final _scrollController = ScrollController();
  final _picker = ImagePicker();
  Message? _replyTo;
  bool _isActiveMember = true;
  ConversationDetails? _details;
  DirectBlockStatus _blockStatus = const DirectBlockStatus();
  bool _unblocking = false;

  @override
  void initState() {
    super.initState();
    _syncConversationState();
    Future.microtask(() {
      if (mounted) {
        ref.read(chatsProvider.notifier).markChatReadLocally(widget.chatId);
      }
    });
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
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
      if (!mounted) {
        return;
      }
      final active = results[0] as bool;
      final details = results[1] as ConversationDetails?;
      final blockStatus = results[2] as DirectBlockStatus;
      setState(() {
        _isActiveMember = active;
        _details = details;
        _blockStatus = blockStatus;
        if (!_isActiveMember || _blockStatus.isBlocked) {
          _replyTo = null;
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
    ref.read(messagesProvider(widget.chatId).notifier).send(
          text,
          replyToId: reply?.id,
          replyPreview: reply?.originalText ?? reply?.text,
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
        builder: (_) => PhotoSendPreviewScreen(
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
    await ref.read(messagesProvider(widget.chatId).notifier).sendImage(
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
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text(AppStrings.photoError)),
        );
      }
    }
  }

  Future<void> _openCameraAttachment() async {
    if (kIsWeb ||
        (defaultTargetPlatform != TargetPlatform.android &&
            defaultTargetPlatform != TargetPlatform.iOS)) {
      final capturedDataUri = await Navigator.of(context).push<String>(
        MaterialPageRoute<String>(
          builder: (_) => const CameraCaptureScreen(),
        ),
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
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 10),
              child: Text(
                'Share contact',
                style: Theme.of(sheetContext).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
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
                      onTap: () => Navigator.pop(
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
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text(AppStrings.actionFailed)),
        );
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
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text(AppStrings.actionFailed)),
        );
      }
    }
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
      builder: (context) => AlertDialog(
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
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text(AppStrings.actionFailed)),
        );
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
    final effectiveLanguage = AppLanguages.byCode(chatOverrideLangCode) ??
        profile?.preferredLanguage;
    final language = effectiveLanguage?.nativeName ?? AppStrings.languageLabel;
    final isGroup = chat?.isGroup ?? _details?.isGroup ?? false;
    final chatName = chat?.name ?? _details?.name ?? '';
    final chatPhoto = chat?.photoPath ?? _details?.avatarUrl;
    final currentUserId = ref.watch(sessionUserIdProvider).valueOrNull;
    final groupMembers = isGroup
        ? (ref.watch(groupMembersProvider(widget.chatId)).valueOrNull ??
            const <GroupMember>[])
        : const <GroupMember>[];
    final headerSubtitle = isGroup
        ? _buildGroupHeaderSubtitle(
            members: groupMembers,
            messages: messages,
            currentUserId: currentUserId,
            currentUserName: profile?.name,
          )
        : '${AppStrings.languageLabel}: $language';
    final showLoadEarlier = notifier.hasMore && messages.isNotEmpty;
    final headerCount = showLoadEarlier ? 1 : 0;
    ref.listen(chatsProvider, (_, _) => _syncConversationState());
    ref.listen(
      chatMembershipTickProvider(widget.chatId),
      (_, _) => _syncConversationState(),
    );

    return Scaffold(
      backgroundColor: AppColors.chatBackground,
      appBar: ChatAppBar(
        name: chatName,
        subtitle: headerSubtitle,
        photoPath: chatPhoto,
        isFavourite: chat?.isFavourite ?? false,
        isGroup: isGroup,
        onFavouriteChanged: _toggleFavourite,
        onTitleTap: () async {
          final target = isGroup ? RouteNames.groupInfo : RouteNames.contactInfo;
          await context.push(
            target.replaceFirst(':id', Uri.encodeComponent(widget.chatId)),
          );
          await _syncConversationState();
        },
      ),
      body: Column(
        children: [
          Expanded(
            child: messages.isEmpty && !isTyping
                ? const EmptyState(
                    message: AppStrings.noMessages,
                    icon: Icons.chat_bubble_outline,
                  )
                : ListView.builder(
                    reverse: true,
                    controller: _scrollController,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    itemCount: headerCount + messages.length + (isTyping ? 1 : 0),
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
                          !showDatePill &&
                          !previous.isOutgoing &&
                          !message.isOutgoing &&
                          ((message.senderId != null &&
                                  previous.senderId != null)
                              ? message.senderId == previous.senderId
                              : (message.senderName?.isNotEmpty ?? false) &&
                                  message.senderName == previous.senderName);
                      final showSenderHeader =
                          isGroup && !message.isOutgoing && !sameSenderAsPrevious;
                      final bubble = MessageBubble(
                        key: ValueKey(message.id),
                        message: message,
                        isGroup: isGroup,
                        showSenderAvatar: showSenderHeader,
                        showSenderName: showSenderHeader,
                        showOriginalByDefault: settings.showOriginalByDefault,
                        fontSize: settings.fontSize.fontSize,
                        showTimestamps: settings.showTimestamps,
                        showTranslationLabels: settings.showTranslationLabels,
                        compactMode: settings.compactMode,
                        onReply: !_isActiveMember ||
                                _blockStatus.isBlocked ||
                                message.status == DeliveryStatus.sending ||
                                message.status == DeliveryStatus.failed
                            ? null
                            : () => setState(() => _replyTo = message),
                        onReport: () => _report(message),
                        onRetryTranslation: message.translationId == null
                            ? null
                            : () async {
                                await ref
                                    .read(repositoryProvider)
                                    ?.retryTranslation(message.translationId!);
                                await notifier.reload();
                              },
                        onRetrySend: () => notifier.retrySend(message.id),
                        onOpenPhoto: message.attachmentUrl == null
                            ? null
                            : () => Navigator.of(context).push(
                                  MaterialPageRoute<void>(
                                    builder: (_) => PhotoViewerScreen(
                                      imageUrl: message.attachmentUrl!,
                                      fileName: message.attachmentFileName ??
                                          'photo.jpg',
                                      senderName: message.isOutgoing
                                          ? AppStrings.you
                                          : (message.senderName ?? chatName),
                                      sentAt: message.createdAt,
                                      chatId: widget.chatId,
                                      messageId: message.id,
                                      attachmentId: message.attachmentId,
                                      onQuickReply: (!_isActiveMember ||
                                              _blockStatus.isBlocked)
                                          ? null
                                          : (text) {
                                              _replyTo = message;
                                              _sendMessage(text);
                                            },
                                    ),
                                  ),
                                ),
                      );
                      if (!showDatePill) {
                        return bubble;
                      }
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          _DateSeparatorPill(label: _formatDateHeader(msgDate)),
                          bubble,
                        ],
                      );
                    },
                  ),
          ),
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
          if (_replyTo != null && _isActiveMember && !_blockStatus.isBlocked)
            Container(
              color: AppColors.secondarySurface,
              child: ListTile(
                dense: true,
                leading: const Icon(Icons.reply, color: AppColors.primary),
                title: Text(
                  '${AppStrings.replyingTo} ${_replyTo!.isOutgoing ? '' : (_replyTo!.senderName ?? '')}'
                      .trim(),
                ),
                subtitle: Text(
                  _replyTo!.originalText ?? _replyTo!.text,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                trailing: IconButton(
                  tooltip: AppStrings.cancel,
                  onPressed: () => setState(() => _replyTo = null),
                  icon: const Icon(Icons.close),
                ),
              ),
            ),
          if (isGroup && !_isActiveMember)
            SafeArea(
              top: false,
              child: Container(
                width: double.infinity,
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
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
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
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
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                              color: AppColors.textSecondary,
                            ),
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
              isRecording: ref.watch(voiceSnippetProvider).status ==
                  VoiceSnippetStatus.recording,
              onPickPhoto: _pickPhotoAttachment,
              onOpenCamera: _openCameraAttachment,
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
  if (diff == 0) {
    return 'Today';
  }
  if (diff == 1) {
    return 'Yesterday';
  }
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
  final day = target.day.toString().padLeft(2, '0');
  return '$day ${months[target.month - 1]} ${target.year}';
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
