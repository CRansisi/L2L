enum DeliveryStatus { sending, sent, delivered, read, failed }

class Message {
  const Message({
    required this.id,
    required this.text,
    required this.isOutgoing,
    this.originalText,
    this.sourceLanguage,
    this.senderId,
    this.senderName,
    this.senderPhone,
    this.senderPhotoPath,
    this.isUncertain = false,
    this.hasFailed = false,
    this.isPending = false,
    this.sequence = 0,
    this.translationId,
    this.status = DeliveryStatus.sent,
    this.deliveredAt,
    this.readAt,
    this.replyToId,
    this.replyPreview,
    this.createdAt,
    this.isDeleted = false,
    this.clientMessageId,
    this.attachmentId,
    this.attachmentUrl,
    this.attachmentMimeType,
    this.attachmentFileName,
  });

  final String id;
  final String text;
  final bool isOutgoing;
  final String? originalText;
  final String? sourceLanguage;
  final String? senderId;
  final String? senderName;
  final String? senderPhone;
  final String? senderPhotoPath;
  final bool isUncertain;
  final bool hasFailed;

  /// Translation for the reader's language is still being produced.
  final bool isPending;
  final int sequence;
  final String? translationId;
  final DeliveryStatus status;
  final DateTime? deliveredAt;
  final DateTime? readAt;
  final String? replyToId;
  final String? replyPreview;
  final DateTime? createdAt;
  final bool isDeleted;
  final String? clientMessageId;
  final String? attachmentId;
  final String? attachmentUrl;
  final String? attachmentMimeType;
  final String? attachmentFileName;

  Message copyWith({DeliveryStatus? status}) => Message(
        id: id,
        text: text,
        isOutgoing: isOutgoing,
        originalText: originalText,
        sourceLanguage: sourceLanguage,
        senderId: senderId,
        senderName: senderName,
        senderPhone: senderPhone,
        senderPhotoPath: senderPhotoPath,
        isUncertain: isUncertain,
        hasFailed: hasFailed,
        isPending: isPending,
        sequence: sequence,
        translationId: translationId,
        status: status ?? this.status,
        deliveredAt: deliveredAt,
        readAt: readAt,
        replyToId: replyToId,
        replyPreview: replyPreview,
        createdAt: createdAt,
        isDeleted: isDeleted,
        clientMessageId: clientMessageId,
        attachmentId: attachmentId,
        attachmentUrl: attachmentUrl,
        attachmentMimeType: attachmentMimeType,
        attachmentFileName: attachmentFileName,
      );
}
