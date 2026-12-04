enum DeliveryStatus { sending, sent, delivered, read, failed }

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
    this.isPending = false,
    this.sequence = 0,
    this.translationId,
    this.status = DeliveryStatus.sent,
    this.replyToId,
    this.replyPreview,
    this.createdAt,
    this.isDeleted = false,
    this.clientMessageId,
  });

  final String id;
  final String text;
  final bool isOutgoing;
  final String? originalText;
  final String? sourceLanguage;
  final String? senderName;
  final bool isUncertain;
  final bool hasFailed;

  /// Translation for the reader's language is still being produced.
  final bool isPending;
  final int sequence;
  final String? translationId;
  final DeliveryStatus status;
  final String? replyToId;
  final String? replyPreview;
  final DateTime? createdAt;
  final bool isDeleted;
  final String? clientMessageId;

  Message copyWith({DeliveryStatus? status}) => Message(
        id: id,
        text: text,
        isOutgoing: isOutgoing,
        originalText: originalText,
        sourceLanguage: sourceLanguage,
        senderName: senderName,
        isUncertain: isUncertain,
        hasFailed: hasFailed,
        isPending: isPending,
        sequence: sequence,
        translationId: translationId,
        status: status ?? this.status,
        replyToId: replyToId,
        replyPreview: replyPreview,
        createdAt: createdAt,
        isDeleted: isDeleted,
        clientMessageId: clientMessageId,
      );
}
