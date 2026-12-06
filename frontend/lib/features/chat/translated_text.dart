import 'package:flutter/material.dart';

import '../../core/constants/app_strings.dart';
import '../../core/theme/app_colors.dart';
import 'mention_text.dart';

class TranslatedText extends StatelessWidget {
  const TranslatedText({
    required this.translatedText,
    required this.originalText,
    required this.sourceLanguage,
    required this.isUncertain,
    required this.hasFailed,
    required this.showOriginal,
    required this.onToggleOriginal,
    this.fontSize = 15.0,
    this.showTranslationLabel = true,
    this.isPending = false,
    this.onRetry,
    this.trailingFooter,
    this.selectable = true,
    this.mentionNames = const [],
    this.currentUserName,
    this.enableMentions = false,
    super.key,
  });

  final String translatedText;
  final String originalText;
  final String sourceLanguage;
  final bool isUncertain;
  final bool hasFailed;
  final bool showOriginal;
  final VoidCallback onToggleOriginal;
  final double fontSize;
  final bool showTranslationLabel;
  final bool isPending;
  final VoidCallback? onRetry;
  final Widget? trailingFooter;
  final bool selectable;
  final List<String> mentionNames;
  final String? currentUserName;
  final bool enableMentions;

  @override
  Widget build(BuildContext context) {
    final textStyle = Theme.of(context).textTheme.bodyMedium?.copyWith(
          fontSize: fontSize,
          height: 1.38,
          color: AppColors.textPrimary,
        );
    final showTranslation =
        !hasFailed && !isPending && translatedText.isNotEmpty;
    final primaryText = showTranslation ? translatedText : originalText;
    final canShowOriginal =
        showTranslation && showOriginal && originalText.isNotEmpty;
    final hasMeta = !isPending &&
        !hasFailed &&
        ((showTranslationLabel && sourceLanguage.isNotEmpty) ||
            originalText.isNotEmpty);
    final footerGoesOnMetaRow =
        trailingFooter != null && hasMeta && !canShowOriginal && !isUncertain;

    final metaWrap = hasMeta
        ? Wrap(
            spacing: 8,
            runSpacing: 2,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (showTranslationLabel && sourceLanguage.isNotEmpty)
                Text(
                  AppStrings.translatedFrom.replaceFirst(
                    '{language}',
                    sourceLanguage,
                  ),
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: AppColors.textSecondary,
                        fontSize: 12,
                      ),
                ),
              if (originalText.isNotEmpty)
                MouseRegion(
                  cursor: SystemMouseCursors.click,
                  child: GestureDetector(
                    onTap: onToggleOriginal,
                    child: Text(
                      showOriginal
                          ? AppStrings.hideOriginal
                          : AppStrings.showOriginal,
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                            color: AppColors.primaryDeep,
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                          decoration: TextDecoration.underline,
                          decorationColor: AppColors.primaryDeep,
                        ),
                  ),
                ),
              ),
            ],
          )
        : null;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Align(
          alignment: Alignment.centerLeft,
          widthFactor: 1.0,
          child: primaryText.isNotEmpty
              ? MentionRichText(
                  text: primaryText,
                  style: textStyle,
                  mentionNames: mentionNames,
                  currentUserName: currentUserName,
                  enableMentions: enableMentions,
                  selectable: selectable,
                )
              : Text(AppStrings.noOriginalAvailable, style: textStyle),
        ),
        if (isPending)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              AppStrings.translating,
              style: Theme.of(context).textTheme.labelSmall,
            ),
          )
        else if (hasFailed) ...[
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              AppStrings.translationFailed,
              style: Theme.of(context)
                  .textTheme
                  .labelMedium
                  ?.copyWith(color: AppColors.error),
            ),
          ),
          if (onRetry != null)
            Align(
              alignment: Alignment.centerLeft,
              widthFactor: 1.0,
              child: TextButton(
                onPressed: onRetry,
                style: const ButtonStyle(
                  minimumSize: WidgetStatePropertyAll(Size(48, 34)),
                  padding: WidgetStatePropertyAll(EdgeInsets.zero),
                  alignment: Alignment.centerLeft,
                ),
                child: const Text(AppStrings.retry),
              ),
            ),
        ] else if (metaWrap != null) ...[
          const SizedBox(height: 4),
          if (footerGoesOnMetaRow)
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Flexible(child: metaWrap),
                const SizedBox(width: 10),
                trailingFooter!,
              ],
            )
          else
            Align(
              alignment: Alignment.centerLeft,
              widthFactor: 1.0,
              child: metaWrap,
            ),
        ],
        if (canShowOriginal) ...[
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 6),
            child: _DashedDivider(color: AppColors.border),
          ),
          Align(
            alignment: Alignment.centerLeft,
            widthFactor: 1.0,
            child: MentionRichText(
              text: originalText,
              style: textStyle?.copyWith(color: AppColors.textSecondary),
              mentionNames: mentionNames,
              currentUserName: currentUserName,
              enableMentions: enableMentions,
              selectable: selectable,
            ),
          ),
        ],
        if (isUncertain)
          Container(
            margin: const EdgeInsets.only(top: 5),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(
              color: AppColors.warningBackground,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              AppStrings.uncertainTranslation,
              style: Theme.of(context)
                  .textTheme
                  .labelSmall
                  ?.copyWith(color: AppColors.warningText),
            ),
          ),
        if (trailingFooter != null && !footerGoesOnMetaRow)
          Padding(
            padding: const EdgeInsets.only(top: 3),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [trailingFooter!],
            ),
          ),
      ],
    );
  }
}

class _DashedDivider extends StatelessWidget {
  const _DashedDivider({required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 1,
      child: CustomPaint(
        size: const Size(0, 1),
        painter: _DashedLinePainter(color),
      ),
    );
  }
}

class _DashedLinePainter extends CustomPainter {
  const _DashedLinePainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1;
    const dashWidth = 4.0;
    const dashSpace = 3.0;
    var startX = 0.0;
    while (startX < size.width) {
      canvas.drawLine(
        Offset(startX, 0),
        Offset((startX + dashWidth).clamp(0, size.width), 0),
        paint,
      );
      startX += dashWidth + dashSpace;
    }
  }

  @override
  bool shouldRepaint(covariant _DashedLinePainter oldDelegate) =>
      oldDelegate.color != color;
}
