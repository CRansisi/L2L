import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/constants/app_strings.dart';
import '../../core/router/route_names.dart';
import '../../data/l2l_repository.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/document_service.dart';
import '../../core/utils/phone_countries.dart';
import '../../models/message.dart';
import '../../shared/widgets/app_avatar.dart';
import 'mention_text.dart';
import 'photo_translation_sheet.dart';
import 'photo_viewer_screen.dart';
import 'translated_text.dart';

class MessageBubble extends StatefulWidget {
  const MessageBubble({
    required this.message,
    required this.isGroup,
    required this.showOriginalByDefault,
    this.conversationId,
    this.showSenderAvatar = true,
    this.showSenderName = true,
    this.fontSize = 15.0,
    this.showTimestamps = true,
    this.showTranslationLabels = true,
    this.compactMode = false,
    this.selectionMode = false,
    this.isSelected = false,
    this.isStarred = false,
    this.isPinned = false,
    this.isHighlighted = false,
    this.mentionNames = const [],
    this.currentUserName,
    this.onTap,
    this.onLongPress,
    this.onReplyTap,
    this.onReply,
    this.onReport,
    this.onRetryTranslation,
    this.onRetrySend,
    this.onTapSender,
    this.onOpenPhoto,
    this.onOpenDocument,
    super.key,
  });

  final Message message;
  final bool isGroup;
  final bool showOriginalByDefault;
  final String? conversationId;
  final bool showSenderAvatar;
  final bool showSenderName;
  final double fontSize;
  final bool showTimestamps;
  final bool showTranslationLabels;
  final bool compactMode;
  final bool selectionMode;
  final bool isSelected;
  final bool isStarred;
  final bool isPinned;
  final bool isHighlighted;
  final List<String> mentionNames;
  final String? currentUserName;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final VoidCallback? onReplyTap;
  final VoidCallback? onReply;
  final VoidCallback? onReport;
  final VoidCallback? onRetryTranslation;
  final VoidCallback? onRetrySend;
  final VoidCallback? onTapSender;
  final VoidCallback? onOpenPhoto;
  final VoidCallback? onOpenDocument;

  @override
  State<MessageBubble> createState() => _MessageBubbleState();
}

class _MessageBubbleState extends State<MessageBubble> {
  late bool _showOriginal;

  static const _senderPalette = <({Color bg, Color fg})>[
    (bg: Color(0xFFFCE7DA), fg: Color(0xFF9A4618)),
    (bg: Color(0xFFD9EFF4), fg: Color(0xFF0B7285)),
    (bg: Color(0xFFE6E3FA), fg: Color(0xFF4F3CC9)),
    (bg: Color(0xFFDDF3E4), fg: Color(0xFF1E7A44)),
    (bg: Color(0xFFF9E2EE), fg: Color(0xFFA62B66)),
  ];

  ({Color bg, Color fg}) _paletteForKey(String key) {
    var hash = 0;
    for (final unit in key.codeUnits) {
      hash = (hash * 31 + unit) & 0x7fffffff;
    }
    return _senderPalette[hash % _senderPalette.length];
  }

  ({Color bg, Color fg}) _paletteForSender(Message message) {
    final key = message.senderId ?? message.senderName ?? message.id;
    return _paletteForKey(key);
  }

  @override
  void initState() {
    super.initState();
    _showOriginal = widget.showOriginalByDefault;
  }

  @override
  void didUpdateWidget(covariant MessageBubble oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.showOriginalByDefault != widget.showOriginalByDefault) {
      _showOriginal = widget.showOriginalByDefault;
    }
  }

  String _statusLabel(DeliveryStatus status) {
    switch (status) {
      case DeliveryStatus.sending:
        return '…';
      case DeliveryStatus.sent:
        return '✓';
      case DeliveryStatus.delivered:
        return '✓✓';
      case DeliveryStatus.read:
        return '\u2713\u2713';
      case DeliveryStatus.failed:
        return AppStrings.notSent;
    }
  }

  String _formatMessageTime(DateTime timestamp) {
    final localTime = timestamp.toLocal();
    final hour = localTime.hour.toString().padLeft(2, '0');
    final minute = localTime.minute.toString().padLeft(2, '0');
    return '$hour:$minute';
  }

  @override
  Widget build(BuildContext context) {
    final message = widget.message;
    final isOutgoing = message.isOutgoing;
    final bubbleColor =
        isOutgoing ? AppColors.outgoingLight : AppColors.incomingLight;
    final labelStyle = Theme.of(context).textTheme.labelSmall?.copyWith(
          color: AppColors.textSecondary,
        );
    final bodyStyle = Theme.of(context).textTheme.bodyMedium?.copyWith(
          fontSize: widget.fontSize,
          height: 1.38,
          color: AppColors.textPrimary,
        );
    final senderPalette = _paletteForSender(message);
    final showTopTail = widget.isGroup && !isOutgoing && widget.showSenderAvatar;

    final radius = BorderRadius.only(
      topLeft: Radius.circular(showTopTail ? 4 : 16),
      topRight: const Radius.circular(16),
      bottomLeft: Radius.circular(isOutgoing ? 16 : 16),
      bottomRight: Radius.circular(isOutgoing ? 4 : 16),
    );

    final formattedSenderPhone =
        PhoneCountries.formatDisplay(message.senderPhone ?? '');

    final maxBubbleWidth = math.min(
      MediaQuery.sizeOf(context).width * 0.78,
      340.0,
    );
    const horizontalPadding = 11.0;
    final showFooter =
        (widget.showTimestamps && message.createdAt != null) || isOutgoing;
    final timeStr = widget.showTimestamps
        ? _formatMessageTime(message.createdAt ?? DateTime.now())
        : '';
    final statusStr = (isOutgoing && !message.isDeleted)
        ? _statusLabel(message.status)
        : '';
    final footerText = [
      if (timeStr.isNotEmpty) timeStr,
      if (statusStr.isNotEmpty) statusStr,
    ].join(' ');
    final footerTextStyle = labelStyle?.copyWith(fontSize: 11);

    final timestampRow = showFooter
        ? Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (widget.showTimestamps)
                Text(
                  timeStr,
                  style: footerTextStyle,
                ),
              if (isOutgoing && !message.isDeleted) ...[
                if (widget.showTimestamps) const SizedBox(width: 4),
                message.status == DeliveryStatus.failed
                    ? TextButton(
                        onPressed: widget.onRetrySend,
                        style: const ButtonStyle(
                          minimumSize: WidgetStatePropertyAll(Size(48, 32)),
                          padding: WidgetStatePropertyAll(EdgeInsets.zero),
                        ),
                        child: Text(
                          statusStr,
                          style: const TextStyle(color: AppColors.error),
                        ),
                      )
                    : Text(
                        statusStr,
                        style: footerTextStyle?.copyWith(
                          color: message.status == DeliveryStatus.read
                              ? AppColors.primary
                              : AppColors.textSecondary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
              ],
            ],
          )
        : null;

    final replySender = message.replyToSenderName?.trim();
    final replyAccentColor = (replySender != null &&
            replySender.isNotEmpty &&
            replySender != AppStrings.you)
        ? _paletteForKey(replySender).fg
        : AppColors.primary;
    final hasReply = (message.replyPreview?.isNotEmpty ?? false) ||
        (replySender?.isNotEmpty ?? false);
    final showSenderRow = widget.isGroup &&
        !isOutgoing &&
        widget.showSenderName &&
        ((message.senderName?.isNotEmpty ?? false) ||
            formattedSenderPhone.isNotEmpty);
    final inlineOutgoing = isOutgoing &&
        !message.isDeleted &&
        !hasReply &&
        message.attachmentUrl == null &&
        !widget.isStarred &&
        !widget.isPinned &&
        !(widget.isGroup && message.text.contains('@')) &&
        timestampRow != null &&
        _fitsOnSingleLine(
          context: context,
          text: message.text,
          style: bodyStyle,
          trailingText: footerText,
          trailingStyle: footerTextStyle,
          maxWidth: maxBubbleWidth - (horizontalPadding * 2),
        );

    final bubbleCard = ConstrainedBox(
      constraints: BoxConstraints(maxWidth: maxBubbleWidth),
      child: GestureDetector(
        onTap: widget.selectionMode && !message.isDeleted ? widget.onTap : null,
        onLongPress: message.isDeleted
            ? null
            : (widget.onLongPress ?? () => _showActions(context, message)),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: bubbleColor,
            borderRadius: radius,
            border: Border.all(
              color: widget.isSelected
                  ? AppColors.primary
                  : (isOutgoing
                      ? AppColors.primary.withValues(alpha: 0.14)
                      : AppColors.border),
              width: widget.isSelected ? 1.5 : 1,
            ),
            boxShadow: [
              BoxShadow(
                color: AppColors.textPrimary.withValues(alpha: 0.04),
                blurRadius: 6,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: horizontalPadding,
              vertical: widget.compactMode ? 5 : 7,
            ),
            child: inlineOutgoing
                ? Row(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      (widget.selectionMode || widget.onLongPress != null)
                          ? Text(message.text, style: bodyStyle)
                          : SelectableText(message.text, style: bodyStyle),
                      const SizedBox(width: 8),
                      timestampRow,
                    ],
                  )
                : IntrinsicWidth(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (showSenderRow)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 4),
                            child: MouseRegion(
                              cursor: widget.onTapSender != null
                                  ? SystemMouseCursors.click
                                  : MouseCursor.defer,
                              child: GestureDetector(
                                onTap: widget.onTapSender,
                                child: Align(
                                alignment: Alignment.centerLeft,
                                widthFactor: 1.0,
                                child: Wrap(
                                  spacing: 8,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    if (message.senderName?.isNotEmpty ?? false)
                                      Text(
                                        message.senderName!,
                                        style: Theme.of(context)
                                            .textTheme
                                            .labelLarge
                                            ?.copyWith(
                                              color: senderPalette.fg,
                                            fontSize: 13.5,
                                            fontWeight: FontWeight.w700,
                                            letterSpacing: 0.15,
                                          ),
                                    ),
                                  if (formattedSenderPhone.isNotEmpty)
                                    Text(
                                      formattedSenderPhone,
                                      style: Theme.of(context)
                                          .textTheme
                                          .labelSmall
                                          ?.copyWith(
                                            color: AppColors.textSecondary,
                                            fontSize: 11.5,
                                          ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                        
                        if (hasReply)
                          GestureDetector(
                            onTap: widget.onReplyTap,
                            child: Container(
                              margin: const EdgeInsets.only(bottom: 5),
                              padding: const EdgeInsets.fromLTRB(9, 5, 9, 5),
                              decoration: BoxDecoration(
                                color: isOutgoing
                                    ? Colors.black.withValues(alpha: 0.05)
                                    : AppColors.secondarySurface,
                                borderRadius: BorderRadius.circular(10),
                                border: Border(
                                  left: BorderSide(
                                    color: replyAccentColor,
                                    width: 3.5,
                                  ),
                                ),
                              ),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  if (replySender != null &&
                                      replySender.isNotEmpty)
                                    Padding(
                                      padding:
                                          const EdgeInsets.only(bottom: 2),
                                      child: Text(
                                        replySender,
                                        style: Theme.of(context)
                                            .textTheme
                                            .labelMedium
                                            ?.copyWith(
                                              color: replyAccentColor,
                                              fontWeight: FontWeight.w700,
                                              fontSize: 12.5,
                                            ),
                                      ),
                                    ),
                                  if (message.replyPreview != null &&
                                      message.replyPreview!.isNotEmpty)
                                    Text(
                                      message.replyPreview!,
                                      style: Theme.of(context)
                                          .textTheme
                                          .bodySmall
                                          ?.copyWith(
                                            color: AppColors.textPrimary
                                                .withValues(alpha: 0.88),
                                            fontSize: 13,
                                            height: 1.32,
                                          ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                        if (message.isDeleted)
                          Text(
                            AppStrings.messageDeleted,
                            style: labelStyle,
                          )
                        else ...[
                          if (message.attachmentUrl != null &&
                              (message.attachmentMimeType ?? '')
                                  .startsWith('image/')) ...[
                            _MessageImageAttachment(
                              url: message.attachmentUrl!,
                              title: message.attachmentFileName ?? '',
                              onTap: widget.selectionMode
                                  ? (widget.onTap ?? () {})
                                  : (widget.onOpenPhoto ??
                                      () => Navigator.of(context).push(
                                            MaterialPageRoute<void>(
                                              builder: (_) =>
                                                  PhotoViewerScreen(
                                                imageUrl:
                                                    message.attachmentUrl!,
                                                fileName:
                                                    message.attachmentFileName ??
                                                        'photo.jpg',
                                                senderName: isOutgoing
                                                    ? AppStrings.you
                                                    : (message.senderName ?? ''),
                                                sentAt: message.createdAt,
                                                messageId: message.id,
                                                attachmentId:
                                                    message.attachmentId,
                                              ),
                                            ),
                                          )),
                            ),
                            if (!widget.selectionMode)
                              Padding(
                                padding: const EdgeInsets.only(top: 5),
                                child: Align(
                                  alignment: Alignment.centerLeft,
                                  child: Consumer(
                                    builder: (context, ref, _) => InkWell(
                                      borderRadius: BorderRadius.circular(12),
                                      onTap: () => showPhotoTranslationSheet(
                                        context,
                                        ref: ref,
                                        imageUrl: message.attachmentUrl!,
                                        mimeType: message.attachmentMimeType,
                                        conversationId: widget.conversationId,
                                        cacheKey: message.attachmentId ??
                                            message.id,
                                      ),
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 8,
                                          vertical: 4,
                                        ),
                                        decoration: BoxDecoration(
                                          color: AppColors.mainSurface
                                              .withValues(alpha: 0.72),
                                          borderRadius:
                                              BorderRadius.circular(12),
                                          border: Border.all(
                                            color: AppColors.primaryDeep
                                                .withValues(alpha: 0.28),
                                          ),
                                        ),
                                        child: const Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Icon(
                                              Icons.translate,
                                              size: 13,
                                              color: AppColors.primaryDeep,
                                            ),
                                            SizedBox(width: 4),
                                            Text(
                                              'Translate photo',
                                              style: TextStyle(
                                                fontSize: 11,
                                                fontWeight: FontWeight.w600,
                                                color: AppColors.primaryDeep,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                          ]
                          else if (message.attachmentUrl != null)
                            _MessageDocumentAttachment(
                              fileName:
                                  (message.attachmentFileName ?? '').trim().isNotEmpty
                                      ? message.attachmentFileName!.trim()
                                      : 'Document',
                              mimeType: message.attachmentMimeType,
                              isOutgoing: isOutgoing,
                              onTap: widget.selectionMode
                                  ? (widget.onTap ?? () {})
                                  : (widget.onOpenDocument ??
                                      () => openDocumentAttachment(
                                            url: message.attachmentUrl!,
                                            fileName:
                                                message.attachmentFileName ??
                                                    'document',
                                            mimeType:
                                                message.attachmentMimeType,
                                          )),
                            ),
                          if (!(message.attachmentUrl != null &&
                              (message.text.trim().isEmpty ||
                                  message.text.trim() == '📷 Photo' ||
                                  (!(message.attachmentMimeType ?? '')
                                          .startsWith('image/') &&
                                      (message.text.trim() == '📄 Document' ||
                                          message.text.trim() ==
                                              '📄 ${(message.attachmentFileName ?? '').trim()}')))))
                            if (isOutgoing)
                              MentionRichText(
                                text: message.text,
                                style: bodyStyle,
                                mentionNames: widget.mentionNames,
                                currentUserName: widget.currentUserName,
                                enableMentions: widget.isGroup,
                                selectable: !widget.selectionMode &&
                                    widget.onLongPress == null,
                              )
                            else if ((message.originalText ?? message.text)
                                    .contains('/join/') &&
                                L2LRepository.extractInviteToken(
                                      message.originalText ?? message.text,
                                    ) !=
                                    null)
                              Builder(
                                builder: (context) {
                                  final raw =
                                      message.originalText ?? message.text;
                                  final token =
                                      L2LRepository.extractInviteToken(raw)!;
                                  final urlMatch = RegExp(r'https?://\S+')
                                      .firstMatch(raw);
                                  final prefix = urlMatch == null
                                      ? raw
                                      : raw.substring(0, urlMatch.start);
                                  final urlText = urlMatch?.group(0) ?? '';
                                  final suffix = urlMatch == null
                                      ? ''
                                      : raw.substring(urlMatch.end);
                                  return Text.rich(
                                    TextSpan(
                                      style: bodyStyle,
                                      children: [
                                        if (prefix.isNotEmpty)
                                          TextSpan(text: prefix),
                                        if (urlText.isNotEmpty)
                                          WidgetSpan(
                                            alignment:
                                                PlaceholderAlignment.baseline,
                                            baseline: TextBaseline.alphabetic,
                                            child: MouseRegion(
                                              cursor: SystemMouseCursors.click,
                                              child: GestureDetector(
                                                onTap: () => context.push(
                                                  RouteNames.joinGroup
                                                      .replaceFirst(
                                                    ':token',
                                                    Uri.encodeComponent(token),
                                                  ),
                                                ),
                                                child: Text(
                                                  urlText,
                                                  style: bodyStyle?.copyWith(
                                                    color:
                                                        AppColors.primaryDeep,
                                                    decoration: TextDecoration
                                                        .underline,
                                                    decorationColor:
                                                        AppColors.primaryDeep,
                                                  ),
                                                ),
                                              ),
                                            ),
                                          ),
                                        if (suffix.isNotEmpty)
                                          TextSpan(text: suffix),
                                      ],
                                    ),
                                  );
                                },
                              )
                            else
                              IgnorePointer(
                                ignoring: widget.selectionMode,
                                child: TranslatedText(
                                  translatedText: message.text,
                                  originalText: message.originalText ?? '',
                                  sourceLanguage:
                                      message.sourceLanguage ?? '',
                                  isUncertain: message.isUncertain,
                                  hasFailed: message.hasFailed,
                                  isPending: message.isPending,
                                  fontSize: widget.fontSize,
                                  showTranslationLabel:
                                      widget.showTranslationLabels,
                                  onRetry: widget.onRetryTranslation,
                                  showOriginal: _showOriginal,
                                  selectable: widget.onLongPress == null &&
                                      !widget.selectionMode,
                                  mentionNames: widget.mentionNames,
                                  currentUserName: widget.currentUserName,
                                  enableMentions: widget.isGroup,
                                  onToggleOriginal: () => setState(
                                    () => _showOriginal = !_showOriginal,
                                  ),
                                ),
                              ),
                        ],
                        if (timestampRow != null ||
                            widget.isStarred ||
                            widget.isPinned)
                          Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: Align(
                              alignment: Alignment.centerRight,
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                alignment: Alignment.centerRight,
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    if (widget.isPinned) ...[
                                      const Icon(
                                        Icons.push_pin,
                                        size: 12,
                                        color: AppColors.primary,
                                      ),
                                      const SizedBox(width: 4),
                                    ],
                                    if (widget.isStarred) ...[
                                      const Icon(
                                        Icons.star,
                                        size: 12,
                                        color: AppColors.star,
                                      ),
                                      const SizedBox(width: 4),
                                    ],
                                    if (timestampRow != null) timestampRow,
                                  ],
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
          ),
        ),
      ),
    );

    final rowContent = (widget.isGroup && !isOutgoing)
        ? Padding(
            padding: EdgeInsets.only(
              top: widget.showSenderAvatar
                  ? (widget.compactMode ? 4 : 8)
                  : (widget.compactMode ? 1 : 2),
              bottom: widget.compactMode ? 1 : 2,
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 34,
                  child: widget.showSenderAvatar
                      ? Container(
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            border: Border.all(color: Colors.white, width: 1.5),
                            boxShadow: [
                              BoxShadow(
                                color: AppColors.textPrimary
                                    .withValues(alpha: 0.08),
                                blurRadius: 4,
                                offset: const Offset(0, 1),
                              ),
                            ],
                          ),
                          child: MouseRegion(
                            cursor: widget.onTapSender != null
                                ? SystemMouseCursors.click
                                : MouseCursor.defer,
                            child: GestureDetector(
                              onTap: widget.onTapSender,
                              child: AppAvatar(
                                name: message.senderName ?? '',
                                photoPath: message.senderPhotoPath,
                                radius: 15.5,
                                    backgroundColor: senderPalette.bg,
                                foregroundColor: senderPalette.fg,
                              ),
                            ),
                          ),
                        )
                      : const SizedBox.shrink(),
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (showTopTail)
                        Transform.translate(
                          offset: const Offset(1, 0),
                          child: CustomPaint(
                            size: const Size(8, 12),
                            painter: _BubbleTailPainter(
                              fillColor: bubbleColor,
                              borderColor: AppColors.border,
                            ),
                          ),
                        )
                      else
                        const SizedBox(width: 8),
                      Flexible(child: bubbleCard),
                    ],
                  ),
                ),
              ],
            ),
          )
        : Align(
            alignment: isOutgoing ? Alignment.centerRight : Alignment.centerLeft,
            child: Padding(
              padding: EdgeInsets.symmetric(vertical: widget.compactMode ? 2 : 5),
              child: bubbleCard,
            ),
          );


    final rowBg = widget.isSelected
        ? AppColors.primary.withValues(alpha: 0.16)
        : (widget.isHighlighted
            ? AppColors.accent.withValues(alpha: 0.18)
            : Colors.transparent);

    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onTap: widget.selectionMode && !message.isDeleted ? widget.onTap : null,
      onLongPress: message.isDeleted ? null : widget.onLongPress,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        decoration: BoxDecoration(
          color: rowBg,
          borderRadius: BorderRadius.circular(10),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 2),
        child: rowContent,
      ),
    );
  }

  bool _fitsOnSingleLine({
    required BuildContext context,
    required String text,
    required TextStyle? style,
    required String trailingText,
    required TextStyle? trailingStyle,
    required double maxWidth,
  }) {
    if (text.contains('\n') || text.isEmpty) {
      return false;
    }
    final scaler = MediaQuery.textScalerOf(context);
    final dir = Directionality.of(context);
    final bodyPainter = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: dir,
      textScaler: scaler,
      maxLines: 1,
    )..layout();
    if (bodyPainter.didExceedMaxLines) {
      return false;
    }
    final trailPainter = TextPainter(
      text: TextSpan(text: trailingText, style: trailingStyle),
      textDirection: dir,
      textScaler: scaler,
      maxLines: 1,
    )..layout();
    return bodyPainter.width + 12 + trailPainter.width <= maxWidth;
  }

  void _showActions(BuildContext context, Message message) {
    showModalBottomSheet<void>(
      context: context,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (widget.onReply != null)
              ListTile(
                leading: const Icon(Icons.reply, color: AppColors.primary),
                title: const Text(AppStrings.reply),
                onTap: () {
                  Navigator.pop(sheetContext);
                  widget.onReply!();
                },
              ),
            if (!message.isOutgoing &&
                message.translationId != null &&
                widget.onReport != null)
              ListTile(
                leading:
                    const Icon(Icons.flag_outlined, color: AppColors.primary),
                title: const Text(AppStrings.reportTranslation),
                onTap: () {
                  Navigator.pop(sheetContext);
                  widget.onReport!();
                },
              ),
          ],
        ),
      ),
    );
  }
}

class _MessageDocumentAttachment extends StatelessWidget {
  const _MessageDocumentAttachment({
    required this.fileName,
    required this.mimeType,
    required this.isOutgoing,
    required this.onTap,
  });

  final String fileName;
  final String? mimeType;
  final bool isOutgoing;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final badge = documentExtensionBadge(fileName, mimeType);
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Material(
        color: isOutgoing
            ? Colors.white.withValues(alpha: 0.55)
            : AppColors.secondarySurface,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: Container(
            constraints: const BoxConstraints(maxWidth: 260),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: AppColors.border.withValues(alpha: 0.8),
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: AppColors.primary.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(9),
                  ),
                  alignment: Alignment.center,
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const Icon(
                        Icons.insert_drive_file_rounded,
                        size: 16,
                        color: AppColors.primaryDeep,
                      ),
                      Text(
                        badge,
                        style: const TextStyle(
                          fontSize: 8.5,
                          fontWeight: FontWeight.w700,
                          color: AppColors.primaryDeep,
                          height: 1.1,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                Flexible(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        fileName,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                              color: AppColors.textPrimary,
                              fontWeight: FontWeight.w600,
                            ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '$badge • Tap to open',
                        style: Theme.of(context).textTheme.labelSmall?.copyWith(
                              color: AppColors.textSecondary,
                            ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                const Icon(
                  Icons.open_in_new_rounded,
                  size: 18,
                  color: AppColors.primaryDeep,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _MessageImageAttachment extends StatelessWidget {
  const _MessageImageAttachment({
    required this.url,
    required this.title,
    required this.onTap,
  });

  final String url;
  final String title;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final provider = AppAvatar.imageProviderFor(url);
    if (provider == null) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: GestureDetector(
        onTap: onTap,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              maxWidth: 260,
              maxHeight: 240,
            ),
            child: Image(
              image: provider,
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) => Container(
                height: 120,
                color: AppColors.secondarySurface,
                child: const Center(
                  child: Icon(Icons.broken_image_outlined),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _BubbleTailPainter extends CustomPainter {
  const _BubbleTailPainter({
    required this.fillColor,
    required this.borderColor,
  });

  final Color fillColor;
  final Color borderColor;

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..moveTo(size.width, 0)
      ..lineTo(0, 0)
      ..quadraticBezierTo(size.width * 0.45, size.height * 0.4, size.width, size.height)
      ..close();

    canvas.drawPath(
      path,
      Paint()
        ..color = fillColor
        ..style = PaintingStyle.fill,
    );

    final borderPath = Path()
      ..moveTo(size.width, 0)
      ..lineTo(0, 0)
      ..quadraticBezierTo(size.width * 0.45, size.height * 0.4, size.width, size.height);
    canvas.drawPath(
      borderPath,
      Paint()
        ..color = borderColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1,
    );
  }

  @override
  bool shouldRepaint(covariant _BubbleTailPainter oldDelegate) =>
      oldDelegate.fillColor != fillColor ||
      oldDelegate.borderColor != borderColor;
}
