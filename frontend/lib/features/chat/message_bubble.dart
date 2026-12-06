import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/constants/app_strings.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/phone_countries.dart';
import '../../models/message.dart';
import '../../shared/widgets/app_avatar.dart';
import 'translated_text.dart';

class MessageBubble extends StatefulWidget {
  const MessageBubble({
    required this.message,
    required this.isGroup,
    required this.showOriginalByDefault,
    this.showSenderAvatar = true,
    this.showSenderName = true,
    this.fontSize = 15.0,
    this.showTimestamps = true,
    this.showTranslationLabels = true,
    this.compactMode = false,
    this.onReply,
    this.onReport,
    this.onRetryTranslation,
    this.onRetrySend,
    super.key,
  });

  final Message message;
  final bool isGroup;
  final bool showOriginalByDefault;
  final bool showSenderAvatar;
  final bool showSenderName;
  final double fontSize;
  final bool showTimestamps;
  final bool showTranslationLabels;
  final bool compactMode;
  final VoidCallback? onReply;
  final VoidCallback? onReport;
  final VoidCallback? onRetryTranslation;
  final VoidCallback? onRetrySend;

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
        onLongPress: message.isDeleted
            ? null
            : () => _showActions(context, message),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: bubbleColor,
            borderRadius: radius,
            border: Border.all(
              color: isOutgoing
                  ? AppColors.primary.withValues(alpha: 0.14)
                  : AppColors.border,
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
                      SelectableText(message.text, style: bodyStyle),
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
                        if (hasReply)
                          Container(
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
                                    padding: const EdgeInsets.only(bottom: 2),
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
                        if (message.isDeleted)
                          Align(
                            alignment: Alignment.centerLeft,
                            widthFactor: 1.0,
                            child: Text(
                              AppStrings.messageDeleted,
                              style: labelStyle,
                            ),
                          )
                        else if (isOutgoing)
                          Align(
                            alignment: Alignment.centerLeft,
                            widthFactor: 1.0,
                            child: SelectableText(
                              message.text,
                              style: bodyStyle,
                            ),
                          )
                        else
                          TranslatedText(
                            translatedText: message.text,
                            originalText: message.originalText ?? '',
                            sourceLanguage: message.sourceLanguage ?? '',
                            isUncertain: message.isUncertain,
                            hasFailed: message.hasFailed,
                            isPending: message.isPending,
                            fontSize: widget.fontSize,
                            showTranslationLabel: widget.showTranslationLabels,
                            onRetry: widget.onRetryTranslation,
                            showOriginal: _showOriginal,
                            onToggleOriginal: () =>
                                setState(() => _showOriginal = !_showOriginal),
                            trailingFooter: timestampRow,
                          ),
                        if ((message.isDeleted || isOutgoing) &&
                            timestampRow != null)
                          Padding(
                            padding: const EdgeInsets.only(top: 2),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.end,
                              children: [timestampRow],
                            ),
                          ),
                      ],
                    ),
                  ),
          ),
        ),
      ),
    );

    if (widget.isGroup && !isOutgoing) {
      return Padding(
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
                            color: AppColors.textPrimary.withValues(alpha: 0.08),
                            blurRadius: 4,
                            offset: const Offset(0, 1),
                          ),
                        ],
                      ),
                      child: AppAvatar(
                        name: message.senderName ?? '',
                        photoPath: message.senderPhotoPath,
                        radius: 15.5,
                        backgroundColor: senderPalette.bg,
                        foregroundColor: senderPalette.fg,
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
      );
    }

    return Align(
      alignment: isOutgoing ? Alignment.centerRight : Alignment.centerLeft,
      child: Padding(
        padding: EdgeInsets.symmetric(vertical: widget.compactMode ? 1.5 : 3),
        child: bubbleCard,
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
