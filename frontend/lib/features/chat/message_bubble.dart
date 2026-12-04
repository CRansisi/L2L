import 'package:flutter/material.dart';

import '../../core/constants/app_strings.dart';
import '../../core/theme/app_colors.dart';
import '../../models/message.dart';
import 'translated_text.dart';

class MessageBubble extends StatefulWidget {
  const MessageBubble({
    required this.message,
    required this.isGroup,
    required this.showOriginalByDefault,
    this.onReply,
    this.onReport,
    this.onRetryTranslation,
    this.onRetrySend,
    super.key,
  });

  final Message message;
  final bool isGroup;
  final bool showOriginalByDefault;
  final VoidCallback? onReply;
  final VoidCallback? onReport;
  final VoidCallback? onRetryTranslation;
  final VoidCallback? onRetrySend;

  @override
  State<MessageBubble> createState() => _MessageBubbleState();
}

class _MessageBubbleState extends State<MessageBubble> {
  late bool _showOriginal;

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
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bubbleColor = isOutgoing
        ? (isDark ? AppColors.outgoingDark : AppColors.outgoingLight)
        : (isDark ? AppColors.incomingDark : AppColors.incomingLight);
    final labelStyle = Theme.of(context).textTheme.labelSmall;
    return Align(
      alignment: isOutgoing ? Alignment.centerRight : Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 340),
        child: GestureDetector(
          onLongPress: message.isDeleted
              ? null
              : () => _showActions(context, message),
          child: Card(
            color: bubbleColor,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (widget.isGroup && !isOutgoing && message.senderName != null)
                    Text(
                      message.senderName!,
                      style: Theme.of(context).textTheme.labelLarge,
                    ),
                  if (message.replyPreview != null)
                    Container(
                      margin: const EdgeInsets.only(bottom: 6),
                      padding: const EdgeInsets.only(left: 8),
                      decoration: BoxDecoration(
                        border: Border(
                          left: BorderSide(
                            color: Theme.of(context).colorScheme.primary,
                            width: 3,
                          ),
                        ),
                      ),
                      child: Text(
                        message.replyPreview!,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: labelStyle,
                      ),
                    ),
                  if (message.isDeleted)
                    Text(AppStrings.messageDeleted, style: labelStyle)
                  else if (isOutgoing)
                    SelectableText(message.text)
                  else
                    TranslatedText(
                      translatedText: message.text,
                      originalText: message.originalText ?? '',
                      sourceLanguage: message.sourceLanguage ?? '',
                      isUncertain: message.isUncertain,
                      hasFailed: message.hasFailed,
                      isPending: message.isPending,
                      onRetry: widget.onRetryTranslation,
                      showOriginal: _showOriginal,
                      onToggleOriginal: () =>
                          setState(() => _showOriginal = !_showOriginal),
                    ),
                  if (message.createdAt != null || isOutgoing)
                    Align(
                      alignment: Alignment.centerRight,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            _formatMessageTime(
                              message.createdAt ?? DateTime.now(),
                            ),
                            style: labelStyle?.copyWith(
                              color: isDark ? Colors.white70 : Colors.black54,
                            ),
                          ),
                          if (isOutgoing && !message.isDeleted) ...[
                            const SizedBox(width: 4),
                            message.status == DeliveryStatus.failed
                                ? TextButton(
                                    onPressed: widget.onRetrySend,
                                    style: const ButtonStyle(
                                      minimumSize:
                                          WidgetStatePropertyAll(Size(48, 48)),
                                    ),
                                    child: Text(_statusLabel(message.status)),
                                  )
                                : Text(
                                    _statusLabel(message.status),
                                    style: labelStyle?.copyWith(
                                      color: message.status == DeliveryStatus.read
                                          ? const Color(0xFF34B7F1)
                                          : null,
                                    ),
                                  ),
                          ],
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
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
                leading: const Icon(Icons.reply),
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
                leading: const Icon(Icons.flag_outlined),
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
