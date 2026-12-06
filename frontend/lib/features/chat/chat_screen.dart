import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/constants/app_strings.dart';
import '../../core/router/route_names.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/notification_feedback_service.dart';
import '../../data/l2l_repository.dart';
import '../../models/message.dart';
import '../../models/voice_snippet.dart';
import '../../providers/backend_providers.dart';
import '../../providers/chats_provider.dart';
import '../../providers/profile_provider.dart';
import '../../providers/settings_provider.dart';
import '../../providers/voice_snippet_provider.dart';
import '../../shared/widgets/empty_state.dart';
import 'chat_app_bar.dart';
import 'message_bubble.dart';
import 'message_composer.dart';
import 'system_event_bubble.dart';
import 'typing_indicator.dart';
import 'voice_snippet_panel.dart';

class ChatScreen extends ConsumerStatefulWidget {
  const ChatScreen({required this.chatId, super.key});

  final String chatId;

  @override
  ConsumerState<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends ConsumerState<ChatScreen> {
  Message? _replyTo;
  bool _isActiveMember = true;
  ConversationDetails? _details;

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

  Future<void> _syncConversationState() async {
    final repo = ref.read(repositoryProvider);
    if (repo == null || !repo.isSignedIn) {
      return;
    }
    try {
      final results = await Future.wait([
        repo.isActiveMember(widget.chatId),
        repo.conversationDetails(widget.chatId),
      ]);
      if (!mounted) {
        return;
      }
      setState(() {
        _isActiveMember = results[0] as bool;
        _details = results[1] as ConversationDetails?;
        if (!_isActiveMember) {
          _replyTo = null;
        }
      });
    } catch (_) {
      // Keep current membership state when offline.
    }
  }

  void _sendMessage(String text) {
    if (!_isActiveMember) {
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
    ref.read(messagesProvider(widget.chatId).notifier).send(
          text,
          replyToId: reply?.id,
          replyPreview: replyPreviewText,
          replyToSenderName: replySenderName,
        );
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
    final language =
        profile?.preferredLanguage?.nativeName ?? AppStrings.languageLabel;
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

    return Scaffold(
      backgroundColor: AppColors.chatBackground,
      appBar: ChatAppBar(
        name: chatName,
        subtitle: headerSubtitle,
        photoPath: chatPhoto,
        isFavourite: chat?.isFavourite ?? false,
        isGroup: isGroup,
        onFavouriteChanged: _toggleFavourite,
        onTitleTap: isGroup
            ? () async {
                await context.push(RouteNames.groupInfo
                    .replaceFirst(':id', Uri.encodeComponent(widget.chatId)));
                await _syncConversationState();
              }
            : null,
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
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    itemCount: headerCount + messages.length + (isTyping ? 1 : 0),
                    itemBuilder: (context, index) {
                      if (showLoadEarlier && index == 0) {
                        return TextButton(
                          onPressed: notifier.loadOlder,
                          child: const Text(AppStrings.loadEarlier),
                        );
                      }
                      final i = index - headerCount;
                      if (isTyping && i == messages.length) {
                        return const TypingIndicator();
                      }
                      final message = messages[i];
                      if (message.isSystemEvent) {
                        return SystemEventBubble(
                          key: ValueKey('event:${message.id}'),
                          message: message,
                          currentUserId: currentUserId,
                          compactMode: settings.compactMode,
                        );
                      }
                      final previous = i > 0 ? messages[i - 1] : null;
                      final sameSenderAsPrevious = previous != null &&
                          !previous.isSystemEvent &&
                          !previous.isOutgoing &&
                          !message.isOutgoing &&
                          ((message.senderId != null &&
                                  previous.senderId != null)
                              ? message.senderId == previous.senderId
                              : (message.senderName?.isNotEmpty ?? false) &&
                                  message.senderName == previous.senderName);
                      final showSenderHeader =
                          isGroup && !message.isOutgoing && !sameSenderAsPrevious;
                      return MessageBubble(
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
          if (_replyTo != null && _isActiveMember)
            _ReplyComposerBanner(
              message: _replyTo!,
              onCancel: () => setState(() => _replyTo = null),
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
          else ...[
            VoiceSnippetPanel(
              conversationId: widget.chatId,
              onConfirmSend: _sendMessage,
            ),
            MessageComposer(
              onSend: _sendMessage,
              isRecording: ref.watch(voiceSnippetProvider).status ==
                  VoiceSnippetStatus.recording,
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
    final body =
        message.text.isNotEmpty ? message.text : (message.originalText ?? '');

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
                          style:
                              Theme.of(context).textTheme.bodySmall?.copyWith(
                                    color: AppColors.textPrimary
                                        .withValues(alpha: 0.88),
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
