class Message {
  const Message({
    required this.id,
    required this.text,
    required this.isOutgoing,
    this.originalText,
    this.sourceLanguage,
    this.senderName,
    this.isUncertain = false,
    this.hasFailed = false,
  });

  final String id;
  final String text;
  final bool isOutgoing;
  final String? originalText;
  final String? sourceLanguage;
  final String? senderName;
  final bool isUncertain;
  final bool hasFailed;
}
