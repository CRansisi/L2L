import 'dart:io';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

Future<bool> downloadMediaFile({
  required String url,
  required String fileName,
}) async {
  try {
    final response = await http.get(Uri.parse(url));
    if (response.statusCode < 200 || response.statusCode >= 300) {
      return false;
    }
    return await downloadMemoryBytes(
      bytes: response.bodyBytes,
      fileName: fileName,
    );
  } catch (_) {
    return false;
  }
}

Future<bool> downloadMemoryBytes({
  required Uint8List bytes,
  required String fileName,
}) async {
  try {
    final dir =
        (await getDownloadsDirectory()) ?? await getApplicationDocumentsDirectory();
    final raw = fileName.trim().isEmpty ? 'download.png' : fileName.trim();
    final safeName = raw.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
    final file = File('${dir.path}${Platform.pathSeparator}$safeName');
    await file.writeAsBytes(bytes, flush: true);
    return true;
  } catch (_) {
    return false;
  }
}
