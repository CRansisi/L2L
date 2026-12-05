import 'package:flutter/material.dart';

import '../../core/constants/app_strings.dart';
import '../../core/theme/app_colors.dart';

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

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (primaryText.isNotEmpty)
          SelectableText(primaryText, style: textStyle)
        else
          Text(AppStrings.noOriginalAvailable, style: textStyle),
        if (isPending)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              AppStrings.translating,
              style: Theme.of(context).textTheme.labelSmall,
            ),
          )
        else if (hasFailed) ...[
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              AppStrings.translationFailed,
              style: Theme.of(context)
                  .textTheme
                  .labelMedium
                  ?.copyWith(color: AppColors.error),
            ),
          ),
          if (onRetry != null)
            TextButton(
              onPressed: onRetry,
              style: const ButtonStyle(
                minimumSize: WidgetStatePropertyAll(Size(48, 36)),
                padding: WidgetStatePropertyAll(EdgeInsets.zero),
                alignment: Alignment.centerLeft,
              ),
              child: const Text(AppStrings.retry),
            ),
        ] else if ((showTranslationLabel && sourceLanguage.isNotEmpty) ||
            originalText.isNotEmpty) ...[
          const SizedBox(height: 6),
          Wrap(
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
                GestureDetector(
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
            ],
          ),
        ],
        if (canShowOriginal) ...[
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 8),
            child: _DashedDivider(color: AppColors.border),
          ),
          SelectableText(
            originalText,
            style: textStyle?.copyWith(
              color: AppColors.textSecondary,
            ),
          ),
        ],
        if (isUncertain)
          Container(
            margin: const EdgeInsets.only(top: 6),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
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
      width: double.infinity,
      child: CustomPaint(painter: _DashedLinePainter(color)),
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
