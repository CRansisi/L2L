import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import 'document_service_types.dart';

/// Prompts for a local document file when supported on non-web platforms.
Future<PickedDocument?> pickDocumentFile() async {
  return null;
}

/// Saves [url] to downloads/temp and launches the platform viewer when possible.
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

    final dir = (await getDownloadsDirectory()) ??
        await getApplicationDocumentsDirectory();
    final file = File('${dir.path}${Platform.pathSeparator}$safeName');
    await file.writeAsBytes(bytes, flush: true);

    if (Platform.isWindows) {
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
