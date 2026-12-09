import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/constants/app_strings.dart';
import '../../core/theme/app_colors.dart';
import '../../models/voice_snippet.dart';
import '../../providers/voice_snippet_provider.dart';

/// Minimalist inline Voice Snippet Translation & Verification panel.
///
/// Displays:
/// - Live recording indicator + elapsed timer + Stop/Cancel
/// - Processing spinner while Gemini transcribes & translates direct audio
/// - Dual-layer verification output:
///   1) Literal / phonetic transcription (with optional manual Edit toggle)
///   2) Contextual meaning confirmation & preferred-language translation
/// - Clean "Check again" retry state for unclear or noisy audio
class VoiceSnippetPanel extends ConsumerStatefulWidget {
  const VoiceSnippetPanel({
    required this.conversationId,
    required this.onConfirmSend,
    super.key,
  });

  final String conversationId;
  final ValueChanged<String> onConfirmSend;

  @override
  ConsumerState<VoiceSnippetPanel> createState() => _VoiceSnippetPanelState();
}

class _VoiceSnippetPanelState extends ConsumerState<VoiceSnippetPanel> {
  final _editController = TextEditingController();

  @override
  void dispose() {
    _editController.dispose();
    super.dispose();
  }

  String _formatTimer(int seconds) {
    final mins = seconds ~/ 60;
    final secs = (seconds % 60).toString().padLeft(2, '0');
    return '$mins:$secs';
  }

  @override
  Widget build(BuildContext context) {
    final voice = ref.watch(voiceSnippetProvider);
    if (!voice.isVisible) {
      return const SizedBox.shrink();
    }
    final notifier = ref.read(voiceSnippetProvider.notifier);
    final colors = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    if (voice.isEditing && _editController.text != voice.editedText) {
      _editController.value = TextEditingValue(
        text: voice.editedText,
        selection: TextSelection.collapsed(offset: voice.editedText.length),
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
      child: Container(
        decoration: BoxDecoration(
          color: AppColors.mainSurface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppColors.border),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.05),
              blurRadius: 8,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: switch (voice.status) {
            VoiceSnippetStatus.recording => _buildRecording(
                context,
                voice.elapsedSeconds,
                notifier,
                colors,
                textTheme,
              ),
            VoiceSnippetStatus.processing => _buildProcessing(
                notifier,
                textTheme,
              ),
            VoiceSnippetStatus.unclear ||
            VoiceSnippetStatus.error =>
              _buildUnclear(context, voice, notifier, colors, textTheme),
            VoiceSnippetStatus.verifying =>
              _buildVerification(context, voice, notifier, colors, textTheme),
            VoiceSnippetStatus.idle => const SizedBox.shrink(),
          },
        ),
      ),
    );
  }

  Widget _buildRecording(
    BuildContext context,
    int elapsed,
    VoiceSnippetNotifier notifier,
    ColorScheme colors,
    TextTheme textTheme,
  ) {
    return Row(
      children: [
        Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(
            color: colors.error,
            shape: BoxShape.circle,
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  AppStrings.voiceListening,
                  maxLines: 1,
                  style: textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                    color: AppColors.textPrimary,
                  ),
                ),
                const SizedBox(width: 6),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 7,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.secondarySurface,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    _formatTimer(elapsed),
                    style: textTheme.labelMedium?.copyWith(
                      color: AppColors.primaryDeep,
                      fontWeight: FontWeight.w700,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(width: 4),
        TextButton(
          style: TextButton.styleFrom(
            minimumSize: const Size(0, 34),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            visualDensity: VisualDensity.compact,
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          ),
          onPressed: notifier.cancel,
          child: const Text(AppStrings.cancel),
        ),
        const SizedBox(width: 4),
        FilledButton.icon(
          style: FilledButton.styleFrom(
            minimumSize: const Size(0, 34),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            visualDensity: VisualDensity.compact,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
            ),
          ),
          onPressed: notifier.stopAndProcess,
          icon: const Icon(Icons.stop, size: 16),
          label: const Text(AppStrings.voiceDoneEditing),
        ),
      ],
    );
  }

  Widget _buildProcessing(
    VoiceSnippetNotifier notifier,
    TextTheme textTheme,
  ) {
    return Row(
      children: [
        const SizedBox(
          width: 18,
          height: 18,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Text(AppStrings.voiceProcessing, style: textTheme.bodyMedium),
        ),
        IconButton(
          tooltip: AppStrings.cancel,
          onPressed: notifier.cancel,
          icon: const Icon(Icons.close, size: 20),
        ),
      ],
    );
  }

  Widget _buildUnclear(
    BuildContext context,
    VoiceSnippetState voice,
    VoiceSnippetNotifier notifier,
    ColorScheme colors,
    TextTheme textTheme,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Icon(Icons.hearing_disabled_outlined, color: colors.error, size: 20),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                voice.errorMessage ?? AppStrings.voiceUnclearDefault,
                style: textTheme.bodySmall?.copyWith(color: colors.error),
              ),
            ),
            IconButton(
              tooltip: AppStrings.cancel,
              onPressed: notifier.cancel,
              icon: const Icon(Icons.close, size: 18),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Align(
          alignment: Alignment.centerRight,
          child: OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              minimumSize: const Size(0, 38),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            ),
            onPressed: () =>
                notifier.startRecording(conversationId: widget.conversationId),
            icon: const Icon(Icons.refresh, size: 18),
            label: const Text(AppStrings.voiceCheckAgain),
          ),
        ),
      ],
    );
  }

  Widget _buildVerification(
    BuildContext context,
    VoiceSnippetState voice,
    VoiceSnippetNotifier notifier,
    ColorScheme colors,
    TextTheme textTheme,
  ) {
    final result = voice.result;
    if (result == null) {
      return const SizedBox.shrink();
    }
    final showTranslationLayer = result.preferredTranslation.isNotEmpty &&
        result.preferredTranslation.toLowerCase() !=
            result.literalTranscription.toLowerCase();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        // Layer 1: Literal / Phonetic Transcription (or manual correction editor)
        Row(
          children: [
            Icon(Icons.mic_none, size: 18, color: colors.primary),
            const SizedBox(width: 6),
            Text(
              '${AppStrings.voiceSpokenLabel} (${result.detectedLanguage})',
              style: textTheme.labelMedium?.copyWith(color: colors.primary),
            ),
            const Spacer(),
            IconButton(
              tooltip: AppStrings.cancel,
              onPressed: notifier.cancel,
              icon: const Icon(Icons.close, size: 18),
              visualDensity: VisualDensity.compact,
            ),
          ],
        ),
        if (voice.isEditing)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: TextField(
              controller: _editController,
              minLines: 1,
              maxLines: 3,
              autofocus: true,
              onChanged: notifier.updateEditedText,
              decoration: const InputDecoration(
                isDense: true,
                border: OutlineInputBorder(),
              ),
            ),
          )
        else ...[
          if (result.literalTranscription.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                result.literalTranscription,
                style: textTheme.bodyMedium,
              ),
            ),
          if (showTranslationLayer)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                '${AppStrings.voiceTranslationLabel}: ${result.preferredTranslation}',
                style: textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
        ],

        // Layer 2: Contextual Meaning Confirmation
        if (result.meaningConfirmation.isNotEmpty)
          Container(
            width: double.infinity,
            margin: const EdgeInsets.only(top: 8),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: AppColors.warningBackground.withValues(alpha: 0.45),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              '${AppStrings.voiceMeaningLabel}: "${result.meaningConfirmation}"',
              style: textTheme.bodySmall,
            ),
          ),

        const SizedBox(height: 10),

        // Confirmation / Edit / Check again controls
        Wrap(
          spacing: 8,
          runSpacing: 6,
          alignment: WrapAlignment.end,
          children: [
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(0, 38),
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              ),
              onPressed: () async {
                await notifier.cancel();
                await notifier.startRecording(
                  conversationId: widget.conversationId,
                );
              },
              icon: const Icon(Icons.refresh, size: 16),
              label: const Text(AppStrings.voiceCheckAgain),
            ),
            TextButton(
              style: TextButton.styleFrom(
                minimumSize: const Size(0, 38),
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              ),
              onPressed: notifier.toggleEditing,
              child: Text(
                voice.isEditing
                    ? AppStrings.voiceDoneEditing
                    : AppStrings.voiceEdit,
              ),
            ),
            FilledButton.icon(
              style: FilledButton.styleFrom(
                minimumSize: const Size(0, 38),
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              ),
              onPressed: () {
                final textToSend = (voice.isEditing
                        ? _editController.text
                        : voice.editedText)
                    .trim();
                if (textToSend.isEmpty) {
                  return;
                }
                widget.onConfirmSend(textToSend);
                notifier.cancel();
              },
              icon: const Icon(Icons.check, size: 18),
              label: const Text(AppStrings.voiceConfirmExact),
            ),
          ],
        ),
      ],
    );
  }
}
