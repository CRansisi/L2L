import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../models/message.dart';
import 'translated_text.dart';

class MessageBubble extends StatefulWidget {
  const MessageBubble({
    required this.message,
    required this.isGroup,
    required this.showOriginalByDefault,
    super.key,
  });

  final Message message;
  final bool isGroup;
  final bool showOriginalByDefault;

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

  @override
  Widget build(BuildContext context) {
    final message = widget.message;
    final isOutgoing = message.isOutgoing;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bubbleColor = isOutgoing
        ? (isDark ? AppColors.outgoingDark : AppColors.outgoingLight)
        : (isDark ? AppColors.incomingDark : AppColors.incomingLight);
    return Align(
      alignment: isOutgoing ? Alignment.centerRight : Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 340),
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
                if (isOutgoing)
                  SelectableText(message.text)
                else
                  TranslatedText(
                    translatedText: message.text,
                    originalText: message.originalText ?? '',
                    sourceLanguage: message.sourceLanguage ?? '',
                    isUncertain: message.isUncertain,
                    hasFailed: message.hasFailed,
                    showOriginal: _showOriginal,
                    onToggleOriginal: () =>
                        setState(() => _showOriginal = !_showOriginal),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
