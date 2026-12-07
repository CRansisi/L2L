import 'dart:typed_data';

/// Maximum file size permitted by the Supabase `attachments` bucket (10 MiB).
const int maxDocumentAttachmentBytes = 10 * 1024 * 1024;

/// Thrown when the user picks a document larger than [maxDocumentAttachmentBytes].
class DocumentTooLargeException implements Exception {
  const DocumentTooLargeException();
}

/// Thrown when the current platform cannot open a native document picker.
class DocumentPickerUnsupportedException implements Exception {
  const DocumentPickerUnsupportedException();
}

/// A document selected by the user to attach and send in a chat message.
class PickedDocument {
  const PickedDocument({
    required this.bytes,
    required this.fileName,
    required this.mimeType,
  });

  final Uint8List bytes;
  final String fileName;
  final String mimeType;
}

/// Infers a MIME type from [fileName] extension when platform pickers omit it.
String inferDocumentMimeType(String fileName) {
  final lower = fileName.trim().toLowerCase();
  final dot = lower.lastIndexOf('.');
  final ext = dot == -1 ? '' : lower.substring(dot + 1);
  return switch (ext) {
    'pdf' => 'application/pdf',
    'txt' || 'log' => 'text/plain',
    'csv' => 'text/csv',
    'md' => 'text/markdown',
    'json' => 'application/json',
    'html' || 'htm' => 'text/html',
    'xml' => 'application/xml',
    'doc' => 'application/msword',
    'docx' =>
      'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
    'xls' => 'application/vnd.ms-excel',
    'xlsx' =>
      'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
    'ppt' => 'application/vnd.ms-powerpoint',
    'pptx' =>
      'application/vnd.openxmlformats-officedocument.presentationml.presentation',
    'rtf' => 'application/rtf',
    'zip' => 'application/zip',
    'png' => 'image/png',
    'jpg' || 'jpeg' => 'image/jpeg',
    'webp' => 'image/webp',
    'gif' => 'image/gif',
    'mp3' => 'audio/mpeg',
    'wav' => 'audio/wav',
    'mp4' => 'video/mp4',
    _ => 'application/octet-stream',
  };
}

/// Short uppercase extension label for document cards (e.g. `PDF`, `DOCX`).
String documentExtensionBadge(String fileName, String? mimeType) {
  final trimmed = fileName.trim();
  final dot = trimmed.lastIndexOf('.');
  if (dot != -1 && dot < trimmed.length - 1) {
    final ext = trimmed.substring(dot + 1).toUpperCase();
    if (ext.length <= 6) {
      return ext;
    }
  }
  final mime = (mimeType ?? '').toLowerCase();
  if (mime == 'application/pdf') return 'PDF';
  if (mime.startsWith('text/')) return 'TXT';
  return 'DOC';
}
