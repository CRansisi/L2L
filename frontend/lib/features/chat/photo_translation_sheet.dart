import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_colors.dart';
import '../../models/image_translation.dart';
import '../../providers/backend_providers.dart';
import 'forward_target_sheet.dart';

/// Opens a modal bottom sheet that runs Gemini Vision OCR + translation on
/// [imageUrl] into the signed-in user's preferred language (or chat language).
Future<void> showPhotoTranslationSheet(
  BuildContext context, {
  required WidgetRef ref,
  required String imageUrl,
  String? mimeType,
  String? conversationId,
  String? cacheKey,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppColors.mainSurface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (_) => _PhotoTranslationSheet(
      imageUrl: imageUrl,
      mimeType: mimeType,
      conversationId: conversationId,
      cacheKey: cacheKey,
    ),
  );
}

class _PhotoTranslationSheet extends ConsumerStatefulWidget {
  const _PhotoTranslationSheet({
    required this.imageUrl,
    this.mimeType,
    this.conversationId,
    this.cacheKey,
  });

  final String imageUrl;
  final String? mimeType;
  final String? conversationId;
  final String? cacheKey;

  @override
  ConsumerState<_PhotoTranslationSheet> createState() =>
      _PhotoTranslationSheetState();
}

class _PhotoTranslationSheetState
    extends ConsumerState<_PhotoTranslationSheet> {
  bool _loading = true;
  String? _error;
  ImageTranslationResult? _result;
  bool _showOriginal = false;

  @override
  void initState() {
    super.initState();
    _run();
  }

  Future<void> _run({bool forceRefresh = false}) async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final repo = ref.read(repositoryProvider);
      if (repo == null || !repo.isSignedIn) {
        throw Exception('Please sign in to translate photos.');
      }
      final bytes = await fetchImageBytesFromUrl(widget.imageUrl);
      if (bytes == null || bytes.isEmpty) {
        throw Exception('Could not load photo bytes.');
      }
      final lower = widget.imageUrl.toLowerCase();
      final mime = (widget.mimeType != null &&
              widget.mimeType!.startsWith('image/'))
          ? widget.mimeType!
          : (lower.contains('.png') || lower.contains('image/png')
              ? 'image/png'
              : 'image/jpeg');

      final res = await repo.translateImage(
        imageBytes: bytes,
        mimeType: mime,
        conversationId: widget.conversationId,
        cacheKey: widget.cacheKey,
        forceRefresh: forceRefresh,
      );
      if (!mounted) return;
      setState(() {
        _result = res;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = 'Could not translate text in this photo. Please try again.';
        _loading = false;
      });
    }
  }

  void _copy(String text) {
    Clipboard.setData(ClipboardData(text: text));
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Copied translation to clipboard'),
        duration: Duration(seconds: 2),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final maxHeight = MediaQuery.of(context).size.height * 0.78;
    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: maxHeight),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 38,
                  height: 4,
                  decoration: BoxDecoration(
                    color: AppColors.border,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  const Icon(
                    Icons.translate,
                    color: AppColors.primaryDeep,
                    size: 22,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Photo Translation',
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                            color: AppColors.textPrimary,
                          ),
                    ),
                  ),
                  if (_result != null &&
                      _result!.hasText &&
                      _result!.detectedLanguage.isNotEmpty)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.secondarySurface,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: AppColors.border),
                      ),
                      child: Text(
                        _result!.detectedLanguage,
                        style: Theme.of(context).textTheme.labelSmall?.copyWith(
                              color: AppColors.primaryDeep,
                              fontSize: 10.5,
                              fontWeight: FontWeight.w600,
                            ),
                      ),
                    ),
                  IconButton(
                    tooltip: 'Re-translate',
                    visualDensity: VisualDensity.compact,
                    onPressed: _loading ? null : () => _run(forceRefresh: true),
                    icon: const Icon(Icons.refresh, size: 19),
                  ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close, size: 20),
                  ),
                ],
              ),
              const Divider(height: 18),
              if (_loading)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 32),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SizedBox(
                        width: 28,
                        height: 28,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.6,
                          color: AppColors.primary,
                        ),
                      ),
                      SizedBox(height: 12),
                      Text(
                        'Reading & translating text in photo...',
                        style: TextStyle(
                          color: AppColors.textSecondary,
                          fontSize: 13.5,
                        ),
                      ),
                    ],
                  ),
                )
              else if (_error != null)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 20),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        _error!,
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: AppColors.error),
                      ),
                      const SizedBox(height: 12),
                      OutlinedButton.icon(
                        onPressed: _run,
                        icon: const Icon(Icons.refresh, size: 18),
                        label: const Text('Retry'),
                      ),
                    ],
                  ),
                )
              else if (_result != null && !_result!.hasText)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 28),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.image_search_outlined,
                        size: 36,
                        color: AppColors.textSecondary,
                      ),
                      SizedBox(height: 10),
                      Text(
                        'No readable text found in this photo.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: AppColors.textSecondary,
                          fontSize: 14,
                        ),
                      ),
                    ],
                  ),
                )
              else if (_result != null)
                Flexible(
                  child: SingleChildScrollView(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (_result!.summary.isNotEmpty) ...[
                          Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: AppColors.secondarySurface,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: AppColors.border),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Quick Summary',
                                  style: Theme.of(context)
                                      .textTheme
                                      .labelSmall
                                      ?.copyWith(
                                        color: AppColors.primaryDeep,
                                        fontWeight: FontWeight.w700,
                                        fontSize: 11,
                                      ),
                                ),
                                const SizedBox(height: 4),
                                SelectableText(
                                  _result!.summary,
                                  style: Theme.of(context)
                                      .textTheme
                                      .bodyMedium
                                      ?.copyWith(
                                        color: AppColors.textPrimary,
                                        fontSize: 14,
                                        height: 1.38,
                                      ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 14),
                        ],
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              'Translated Text',
                              style: Theme.of(context)
                                  .textTheme
                                  .labelMedium
                                  ?.copyWith(
                                    color: AppColors.textSecondary,
                                    fontWeight: FontWeight.w600,
                                  ),
                            ),
                            TextButton.icon(
                              onPressed: () => _copy(_result!.translatedText),
                              style: TextButton.styleFrom(
                                visualDensity: VisualDensity.compact,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 4,
                                ),
                              ),
                              icon: const Icon(Icons.copy, size: 15),
                              label: const Text(
                                'Copy',
                                style: TextStyle(fontSize: 12),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        SelectableText(
                          _result!.translatedText,
                          style:
                              Theme.of(context).textTheme.bodyMedium?.copyWith(
                                    color: AppColors.textPrimary,
                                    fontSize: 15,
                                    height: 1.42,
                                  ),
                        ),
                        if (_result!.extractedText.isNotEmpty) ...[
                          const SizedBox(height: 12),
                          Align(
                            alignment: Alignment.centerLeft,
                            child: GestureDetector(
                              onTap: () => setState(
                                () => _showOriginal = !_showOriginal,
                              ),
                              child: Text(
                                _showOriginal
                                    ? 'Hide original'
                                    : 'Show original',
                                style: Theme.of(context)
                                    .textTheme
                                    .labelSmall
                                    ?.copyWith(
                                      color: AppColors.primaryDeep,
                                      fontSize: 11,
                                      fontWeight: FontWeight.w500,
                                      decoration: TextDecoration.underline,
                                      decorationColor: AppColors.primaryDeep,
                                    ),
                              ),
                            ),
                          ),
                          if (_showOriginal) ...[
                            const Divider(height: 14),
                            SelectableText(
                              _result!.extractedText,
                              style: Theme.of(context)
                                  .textTheme
                                  .bodySmall
                                  ?.copyWith(
                                    color: AppColors.textSecondary,
                                    fontSize: 12.5,
                                    height: 1.36,
                                  ),
                            ),
                            if (_result!.detectedLanguage.isNotEmpty)
                              Padding(
                                padding: const EdgeInsets.only(top: 3),
                                child: Text(
                                  '- ${_result!.detectedLanguage}',
                                  style: Theme.of(context)
                                      .textTheme
                                      .labelSmall
                                      ?.copyWith(
                                        color: AppColors.textSecondary
                                            .withValues(alpha: 0.78),
                                        fontSize: 10,
                                        fontStyle: FontStyle.italic,
                                      ),
                                ),
                              ),
                          ],
                        ],
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
