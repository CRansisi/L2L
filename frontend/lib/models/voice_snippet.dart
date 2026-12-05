enum VoiceSnippetStatus {
  idle,
  recording,
  processing,
  verifying,
  unclear,
  error,
}

class VoiceSnippetResult {
  const VoiceSnippetResult({
    required this.detectedLanguage,
    required this.literalTranscription,
    required this.nativeTranscription,
    required this.meaningConfirmation,
    required this.preferredTranslation,
    required this.audioUnclear,
    this.unclearReason,
  });

  factory VoiceSnippetResult.fromJson(Map<String, dynamic> json) {
    return VoiceSnippetResult(
      detectedLanguage: (json['detected_language'] as String?) ?? 'unknown',
      literalTranscription:
          (json['literal_transcription'] as String?)?.trim() ?? '',
      nativeTranscription:
          (json['native_transcription'] as String?)?.trim() ?? '',
      meaningConfirmation:
          (json['meaning_confirmation'] as String?)?.trim() ?? '',
      preferredTranslation:
          (json['preferred_translation'] as String?)?.trim() ?? '',
      audioUnclear: json['audio_unclear'] == true,
      unclearReason: json['unclear_reason'] as String?,
    );
  }

  final String detectedLanguage;
  final String literalTranscription;
  final String nativeTranscription;
  final String meaningConfirmation;
  final String preferredTranslation;
  final bool audioUnclear;
  final String? unclearReason;

  /// Best text to send into the chat when confirmed.
  String get defaultSendText {
    if (preferredTranslation.isNotEmpty) {
      return preferredTranslation;
    }
    if (nativeTranscription.isNotEmpty) {
      return nativeTranscription;
    }
    return literalTranscription;
  }
}

class VoiceSnippetState {
  const VoiceSnippetState({
    this.status = VoiceSnippetStatus.idle,
    this.elapsedSeconds = 0,
    this.result,
    this.editedText = '',
    this.isEditing = false,
    this.errorMessage,
  });

  final VoiceSnippetStatus status;
  final int elapsedSeconds;
  final VoiceSnippetResult? result;
  final String editedText;
  final bool isEditing;
  final String? errorMessage;

  bool get isVisible => status != VoiceSnippetStatus.idle;

  VoiceSnippetState copyWith({
    VoiceSnippetStatus? status,
    int? elapsedSeconds,
    VoiceSnippetResult? result,
    bool clearResult = false,
    String? editedText,
    bool? isEditing,
    String? errorMessage,
    bool clearError = false,
  }) {
    return VoiceSnippetState(
      status: status ?? this.status,
      elapsedSeconds: elapsedSeconds ?? this.elapsedSeconds,
      result: clearResult ? null : (result ?? this.result),
      editedText: editedText ?? this.editedText,
      isEditing: isEditing ?? this.isEditing,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }
}
