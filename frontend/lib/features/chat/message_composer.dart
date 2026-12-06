import 'package:flutter/material.dart';

import '../../core/constants/app_limits.dart';
import '../../core/constants/app_strings.dart';
import '../../core/theme/app_colors.dart';
import '../../shared/widgets/app_avatar.dart';
import 'mention_text.dart';

class MessageComposer extends StatefulWidget {
  const MessageComposer({
    required this.onSend,
    this.onVoiceTap,
    this.onPickPhoto,
    this.onOpenCamera,
    this.onPickDocument,
    this.onShareContact,
    this.mentionCandidates = const [],
    this.isRecording = false,
    super.key,
  });

  final ValueChanged<String> onSend;
  final VoidCallback? onVoiceTap;
  final VoidCallback? onPickPhoto;
  final VoidCallback? onOpenCamera;
  final VoidCallback? onPickDocument;
  final VoidCallback? onShareContact;
  final List<MentionCandidate> mentionCandidates;
  final bool isRecording;

  @override
  State<MessageComposer> createState() => _MessageComposerState();
}

class _MessageComposerState extends State<MessageComposer> {
  final _controller = TextEditingController();
  bool _showStickers = false;

  static const _stickers = <String>[
    '🙏 Ayubowan!',
    '👋 Vanakkam!',
    '❤️ Thanks!',
    '😂 Haha!',
    '👍 Okay',
    '🎉 Congrats!',
    '☕ Tea time?',
    '🔥 Awesome!',
  ];

  static const _emojis = <String>[
    '😊',
    '😂',
    '❤️',
    '🙏',
    '👍',
    '🎉',
    '😍',
    '🔥',
    '🤝',
    '👌',
    '😭',
    '🥳',
    '😅',
    '✨',
    '🙌',
    '☕',
  ];

  @override
  void initState() {
    super.initState();
    _controller.addListener(_onControllerChanged);
  }

  void _onControllerChanged() {
    if (mounted) {
      setState(() {});
    }
  }

  @override
  void dispose() {
    _controller.removeListener(_onControllerChanged);
    _controller.dispose();
    super.dispose();
  }

  ({int start, int end, String query})? _activeMentionTrigger() {
    if (widget.mentionCandidates.isEmpty) {
      return null;
    }
    final text = _controller.text;
    final sel = _controller.selection;
    final cursor = sel.isValid ? sel.baseOffset : text.length;
    if (cursor <= 0 || cursor > text.length) {
      return null;
    }
    final before = text.substring(0, cursor);
    final atIndex = before.lastIndexOf('@');
    if (atIndex == -1) {
      return null;
    }
    if (atIndex > 0 && !RegExp(r'\s').hasMatch(before[atIndex - 1])) {
      return null;
    }
    final query = before.substring(atIndex + 1);
    if (query.contains('\n')) {
      return null;
    }
    return (start: atIndex, end: cursor, query: query);
  }

  List<MentionCandidate> _matchingMentions(String query) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) {
      return widget.mentionCandidates;
    }
    final starts = <MentionCandidate>[];
    final contains = <MentionCandidate>[];
    for (final c in widget.mentionCandidates) {
      final lower = c.name.toLowerCase();
      if (lower.startsWith(q)) {
        starts.add(c);
      } else if (lower.contains(q)) {
        contains.add(c);
      }
    }
    return [...starts, ...contains];
  }

  void _applyMention(
    ({int start, int end, String query}) trigger,
    MentionCandidate candidate,
  ) {
    final text = _controller.text;
    final insertion = '@${candidate.name} ';
    final next = text.replaceRange(trigger.start, trigger.end, insertion);
    if (next.length > AppLimits.messageCharacters) {
      return;
    }
    _controller.value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(
        offset: trigger.start + insertion.length,
      ),
    );
  }

  void _send() {
    final text = _controller.text.trim();
    if (text.isEmpty) {
      return;
    }
    widget.onSend(text);
    _controller.clear();
    setState(() => _showStickers = false);
  }

  void _insertText(String value) {
    final selection = _controller.selection;
    final current = _controller.text;
    final start = selection.isValid ? selection.start : current.length;
    final end = selection.isValid ? selection.end : current.length;
    final next = current.replaceRange(start, end, value);
    if (next.length > AppLimits.messageCharacters) {
      return;
    }
    _controller.value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(offset: start + value.length),
    );
    setState(() {});
  }

  void _showAttachmentSheet() {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 4, 12, 20),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              _AttachmentOption(
                icon: Icons.photo_library_outlined,
                label: AppStrings.photosTab,
                color: AppColors.primary,
                onTap: () {
                  Navigator.pop(sheetContext);
                  widget.onPickPhoto?.call();
                },
              ),
              _AttachmentOption(
                icon: Icons.camera_alt_outlined,
                label: AppStrings.camera,
                color: AppColors.primaryDeep,
                onTap: () {
                  Navigator.pop(sheetContext);
                  widget.onOpenCamera?.call();
                },
              ),
              _AttachmentOption(
                icon: Icons.insert_drive_file_outlined,
                label: 'Document',
                color: const Color(0xFF5B6AD0),
                onTap: () {
                  Navigator.pop(sheetContext);
                  widget.onPickDocument?.call();
                },
              ),
              _AttachmentOption(
                icon: Icons.person_outline,
                label: 'Share contact',
                color: AppColors.accent,
                onTap: () {
                  Navigator.pop(sheetContext);
                  widget.onShareContact?.call();
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final hasText = _controller.text.trim().isNotEmpty;
    final hasAttachments = widget.onPickPhoto != null ||
        widget.onOpenCamera != null ||
        widget.onPickDocument != null ||
        widget.onShareContact != null;
    final mentionTrigger = _activeMentionTrigger();
    final mentionMatches = mentionTrigger == null
        ? const <MentionCandidate>[]
        : _matchingMentions(mentionTrigger.query);

    return Container(
      color: AppColors.chatBackground,
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (mentionTrigger != null && mentionMatches.isNotEmpty)
              Container(
                width: double.infinity,
                margin: const EdgeInsets.fromLTRB(12, 6, 12, 2),
                constraints: const BoxConstraints(maxHeight: 230),
                decoration: BoxDecoration(
                  color: AppColors.mainSurface,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: AppColors.border),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.08),
                      blurRadius: 12,
                      offset: const Offset(0, 3),
                    ),
                  ],
                ),
                clipBehavior: Clip.antiAlias,
                child: Material(
                  type: MaterialType.transparency,
                  child: ListView.separated(
                    shrinkWrap: true,
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    itemCount: mentionMatches.length,
                    separatorBuilder: (_, _) => const Divider(
                      height: 1,
                      indent: 64,
                    ),
                    itemBuilder: (context, index) {
                      final item = mentionMatches[index];
                      return ListTile(
                        dense: true,
                        visualDensity: VisualDensity.compact,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 2,
                        ),
                        leading: item.isAll
                            ? CircleAvatar(
                                radius: 19,
                                backgroundColor: AppColors.secondarySurface,
                                child: const Icon(
                                  Icons.groups_outlined,
                                  color: AppColors.primaryDeep,
                                  size: 20,
                                ),
                              )
                            : AppAvatar(
                                name: item.name,
                                photoPath: item.photoPath,
                                radius: 19,
                              ),
                        title: Text(
                          item.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style:
                              Theme.of(context).textTheme.bodyMedium?.copyWith(
                                    color: AppColors.textPrimary,
                                    fontWeight: FontWeight.w600,
                                  ),
                        ),
                        subtitle: (item.subtitle ?? '').trim().isEmpty
                            ? null
                            : Text(
                                item.subtitle!,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context)
                                    .textTheme
                                    .bodySmall
                                    ?.copyWith(color: AppColors.textSecondary),
                              ),
                        onTap: () => _applyMention(mentionTrigger, item),
                      );
                    },
                  ),
                ),
              ),
            if (_showStickers)
              Container(
                width: double.infinity,
                margin: const EdgeInsets.fromLTRB(12, 6, 12, 0),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: AppColors.mainSurface,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: AppColors.border),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final sticker in _stickers)
                          ActionChip(
                            label: Text(sticker),
                            backgroundColor: AppColors.secondarySurface,
                            side: const BorderSide(color: AppColors.border),
                            onPressed: () {
                              widget.onSend(sticker);
                              setState(() => _showStickers = false);
                            },
                          ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 4,
                      runSpacing: 4,
                      children: [
                        for (final emoji in _emojis)
                          InkWell(
                            borderRadius: BorderRadius.circular(8),
                            onTap: () => _insertText(emoji),
                            child: Padding(
                              padding: const EdgeInsets.all(6),
                              child: Text(
                                emoji,
                                style: const TextStyle(fontSize: 20),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(
                    child: Container(
                      decoration: BoxDecoration(
                        color: AppColors.mainSurface,
                        borderRadius: BorderRadius.circular(24),
                        border: Border.all(color: AppColors.border),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          IconButton(
                            tooltip: 'Stickers & emoji',
                            onPressed: () =>
                                setState(() => _showStickers = !_showStickers),
                            icon: Icon(
                              _showStickers
                                  ? Icons.keyboard_alt_outlined
                                  : Icons.emoji_emotions_outlined,
                              color: _showStickers
                                  ? AppColors.primary
                                  : AppColors.textSecondary,
                            ),
                            constraints: const BoxConstraints(
                              minWidth: 44,
                              minHeight: 46,
                            ),
                          ),
                          Expanded(
                            child: TextField(
                              controller: _controller,
                              minLines: 1,
                              maxLines: 4,
                              maxLength: AppLimits.messageCharacters,
                              onChanged: (_) => setState(() {}),
                              textInputAction: TextInputAction.newline,
                              decoration: const InputDecoration(
                                hintText: AppStrings.messageHint,
                                counterText: '',
                                border: InputBorder.none,
                                enabledBorder: InputBorder.none,
                                focusedBorder: InputBorder.none,
                                filled: false,
                                contentPadding: EdgeInsets.symmetric(
                                  horizontal: 4,
                                  vertical: 12,
                                ),
                              ),
                            ),
                          ),
                          if (hasAttachments)
                            IconButton(
                              tooltip: 'Attachments',
                              onPressed: _showAttachmentSheet,
                              icon: const Icon(
                                Icons.attach_file,
                                color: AppColors.textSecondary,
                              ),
                              constraints: const BoxConstraints(
                                minWidth: 42,
                                minHeight: 46,
                              ),
                            ),
                          if (widget.onOpenCamera != null)
                            IconButton(
                              tooltip: AppStrings.camera,
                              onPressed: widget.onOpenCamera,
                              icon: const Icon(
                                Icons.camera_alt_outlined,
                                color: AppColors.textSecondary,
                              ),
                              constraints: const BoxConstraints(
                                minWidth: 42,
                                minHeight: 46,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (_controller.text.length > 350)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 4),
                          child: Semantics(
                            label: AppStrings.messageCharacterCount(
                              _controller.text.length,
                              AppLimits.messageCharacters,
                            ),
                            child: Text(
                              AppStrings.messageCount(
                                _controller.text.length,
                                AppLimits.messageCharacters,
                              ),
                              style: Theme.of(context).textTheme.labelSmall,
                            ),
                          ),
                        ),
                      Material(
                        color: (hasText || widget.isRecording)
                            ? (widget.isRecording
                                ? AppColors.error
                                : AppColors.primary)
                            : AppColors.primary,
                        shape: const CircleBorder(),
                        child: IconButton(
                          tooltip: hasText
                              ? AppStrings.send
                              : (widget.isRecording
                                  ? AppStrings.voiceStopTooltip
                                  : AppStrings.voiceRecordTooltip),
                          onPressed: hasText ? _send : widget.onVoiceTap,
                          icon: Icon(
                            hasText
                                ? Icons.send
                                : (widget.isRecording
                                    ? Icons.stop
                                    : Icons.mic_none),
                            color: Colors.white,
                            size: 20,
                          ),
                          constraints: const BoxConstraints(
                            minWidth: 48,
                            minHeight: 48,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AttachmentOption extends StatelessWidget {
  const _AttachmentOption({
    required this.icon,
    required this.label,
    required this.color,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircleAvatar(
              radius: 24,
              backgroundColor: color.withValues(alpha: 0.14),
              child: Icon(icon, color: color),
            ),
            const SizedBox(height: 8),
            Text(
              label,
              style: Theme.of(context).textTheme.labelMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
            ),
          ],
        ),
      ),
    );
  }
}
