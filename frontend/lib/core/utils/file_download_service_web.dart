// ignore_for_file: avoid_web_libraries_in_flutter, deprecated_member_use
import 'dart:html' as html;
import 'dart:typed_data';

import 'package:http/http.dart' as http;

Future<bool> downloadMediaFile({
  required String url,
  required String fileName,
}) async {
  try {
    final safeName = fileName.trim().isEmpty ? 'download' : fileName.trim();
    if (url.startsWith('data:')) {
      final anchor = html.AnchorElement(href: url)
        ..setAttribute('download', safeName)
        ..style.display = 'none';
      html.document.body?.append(anchor);
      anchor.click();
      anchor.remove();
      return true;
    }

    final response = await http.get(Uri.parse(url));
    if (response.statusCode >= 200 && response.statusCode < 300) {
      return await downloadMemoryBytes(
        bytes: response.bodyBytes,
        fileName: safeName,
      );
    }

    final anchor = html.AnchorElement(href: url)
      ..setAttribute('download', safeName)
      ..target = '_blank';
    anchor.click();
    return true;
  } catch (_) {
    return false;
  }
}

Future<bool> downloadMemoryBytes({
  required Uint8List bytes,
  required String fileName,
}) async {
  try {
    final safeName = fileName.trim().isEmpty ? 'download.png' : fileName.trim();
    final blob = html.Blob(<Uint8List>[bytes]);
    final objectUrl = html.Url.createObjectUrlFromBlob(blob);
    final anchor = html.AnchorElement(href: objectUrl)
      ..setAttribute('download', safeName)
      ..style.display = 'none';
    html.document.body?.append(anchor);
    anchor.click();
    anchor.remove();
    html.Url.revokeObjectUrl(objectUrl);
    return true;
  } catch (_) {
    return false;
  }
}
