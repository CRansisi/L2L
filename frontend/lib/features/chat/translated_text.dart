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
  final bool isPending;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final strings = Theme.of(context).colorScheme;
    final displayedText =
        hasFailed || isPending || showOriginal ? originalText : translatedText;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (displayedText.isNotEmpty)
          SelectableText(displayedText)
        else
          const Text(AppStrings.noOriginalAvailable),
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
                  ?.copyWith(color: strings.error),
            ),
          ),
          if (onRetry != null)
            TextButton(
              onPressed: onRetry,
              style: const ButtonStyle(
                minimumSize: WidgetStatePropertyAll(Size(48, 48)),
                padding: WidgetStatePropertyAll(EdgeInsets.zero),
                alignment: Alignment.centerLeft,
              ),
              child: const Text(AppStrings.retry),
            ),
        ] else ...[
          if (sourceLanguage.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              AppStrings.translatedFrom.replaceFirst(
                '{language}',
                sourceLanguage,
              ),
              style: Theme.of(context).textTheme.labelSmall,
            ),
          ),
          if (originalText.isNotEmpty)
            TextButton(
              onPressed: onToggleOriginal,
              style: const ButtonStyle(
                minimumSize: WidgetStatePropertyAll(Size(48, 48)),
                padding: WidgetStatePropertyAll(EdgeInsets.zero),
                alignment: Alignment.centerLeft,
              ),
              child: Text(
                showOriginal
                    ? AppStrings.hideOriginal
                    : AppStrings.showOriginal,
              ),
            ),
        ],
        if (isUncertain)
          Container(
            margin: const EdgeInsets.only(top: 4),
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
