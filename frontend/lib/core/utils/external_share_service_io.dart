import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

const _shareChannel = MethodChannel('com.bhashabridge.bhasha_bridge/share');

Future<Uint8List?> _loadBytesFromUrl(String url) async {
  final trimmed = url.trim();
  if (trimmed.startsWith('data:')) {
    final comma = trimmed.indexOf(',');
    if (comma == -1) {
      return null;
    }
    return base64Decode(trimmed.substring(comma + 1));
  }
  final response = await http.get(Uri.parse(trimmed));
  if (response.statusCode >= 200 && response.statusCode < 300) {
    return response.bodyBytes;
  }
  return null;
}

Future<bool> shareImageExternally({
  required String url,
  required String fileName,
  String? caption,
}) async {
  if (defaultTargetPlatform != TargetPlatform.android) {
    return false;
  }
  try {
    final bytes = await _loadBytesFromUrl(url);
    if (bytes == null || bytes.isEmpty) {
      return false;
    }
    final dir = await getTemporaryDirectory();
    final safeName = fileName.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
    final file = File(
      '${dir.path}${Platform.pathSeparator}${safeName.isEmpty ? 'photo.jpg' : safeName}',
    );
    await file.writeAsBytes(bytes, flush: true);

    final result = await _shareChannel.invokeMethod<bool>(
      'shareImage',
      {
        'filePath': file.path,
        'title': fileName,
        'text': caption ?? '',
      },
    );
    return result ?? false;
  } catch (_) {
    return false;
  }
}
