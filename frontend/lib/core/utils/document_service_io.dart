import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import 'document_service_types.dart';

const MethodChannel _documentChannel = MethodChannel(
  'com.bhashabridge.bhasha_bridge/documents',
);

/// Prompts for a local document file via the native Android document picker.
Future<PickedDocument?> pickDocumentFile() async {
  if (defaultTargetPlatform != TargetPlatform.android) {
    throw const DocumentPickerUnsupportedException();
  }
  final raw = await _documentChannel.invokeMapMethod<String, dynamic>(
    'pickDocument',
  );
  if (raw == null) {
    return null;
  }
  if (raw['tooLarge'] == true) {
    throw const DocumentTooLargeException();
  }
  final bytesRaw = raw['bytes'];
  final Uint8List? bytes = bytesRaw is Uint8List
      ? bytesRaw
      : (bytesRaw is List<int> ? Uint8List.fromList(bytesRaw) : null);
  if (bytes == null || bytes.isEmpty) {
    return null;
  }
  if (bytes.length > maxDocumentAttachmentBytes) {
    throw const DocumentTooLargeException();
  }
  final rawName = (raw['fileName'] as String? ?? '').trim();
  final fileName = rawName.isEmpty ? 'document' : rawName;
  final rawMime = (raw['mimeType'] as String? ?? '').trim();
  final mimeType =
      rawMime.isNotEmpty && rawMime != 'application/octet-stream'
          ? rawMime
          : inferDocumentMimeType(fileName);
  return PickedDocument(
    bytes: bytes,
    fileName: fileName,
    mimeType: mimeType,
  );
}

/// Saves [url] to temp/downloads and launches the platform viewer when possible.
Future<bool> openDocumentAttachment({
  required String url,
  required String fileName,
  String? mimeType,
}) async {
  try {
    final safeRaw = fileName.trim().isEmpty ? 'document' : fileName.trim();
    final safeName = safeRaw.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');

    Uint8List bytes;
    if (url.startsWith('data:')) {
      final comma = url.indexOf(',');
      if (comma == -1) {
        return false;
      }
      bytes = base64Decode(url.substring(comma + 1));
    } else {
      final response = await http.get(Uri.parse(url));
      if (response.statusCode < 200 || response.statusCode >= 300) {
        return false;
      }
      bytes = response.bodyBytes;
    }

    final isAndroid = defaultTargetPlatform == TargetPlatform.android;
    final dir = isAndroid
        ? await getTemporaryDirectory()
        : ((await getDownloadsDirectory()) ??
            await getApplicationDocumentsDirectory());
    final file = File('${dir.path}${Platform.pathSeparator}$safeName');
    await file.writeAsBytes(bytes, flush: true);

    if (isAndroid) {
      final resolvedMime = (mimeType ?? '').trim().isNotEmpty
          ? mimeType!.trim()
          : inferDocumentMimeType(safeName);
      final opened = await _documentChannel.invokeMethod<bool>(
        'openDocument',
        {
          'filePath': file.path,
          'mimeType': resolvedMime,
          'title': safeRaw,
        },
      );
      return opened ?? false;
    } else if (Platform.isWindows) {
      await Process.run('cmd', <String>['/c', 'start', '', file.path]);
    } else if (Platform.isMacOS) {
      await Process.run('open', <String>[file.path]);
    } else if (Platform.isLinux) {
      await Process.run('xdg-open', <String>[file.path]);
    }
    return true;
  } catch (_) {
    return false;
  }
}
