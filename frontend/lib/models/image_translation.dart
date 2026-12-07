class ImageTranslationResult {
  const ImageTranslationResult({
    required this.hasText,
    required this.detectedLanguage,
    required this.summary,
    required this.translatedText,
    required this.extractedText,
    this.model = '',
  });

  final bool hasText;
  final String detectedLanguage;
  final String summary;
  final String translatedText;
  final String extractedText;
  final String model;

  Map<String, dynamic> toJson() => {
        'has_text': hasText,
        'detected_language': detectedLanguage,
        'summary': summary,
        'translated_text': translatedText,
        'extracted_text': extractedText,
        'model': model,
      };

  factory ImageTranslationResult.fromJson(Map<String, dynamic> json) {
    return ImageTranslationResult(
      hasText: json['has_text'] == true,
      detectedLanguage: (json['detected_language'] as String? ?? '').trim(),
      summary: (json['summary'] as String? ?? '').trim(),
      translatedText: (json['translated_text'] as String? ?? '').trim(),
      extractedText: (json['extracted_text'] as String? ?? '').trim(),
      model: (json['model'] as String? ?? '').trim(),
    );
  }
}
