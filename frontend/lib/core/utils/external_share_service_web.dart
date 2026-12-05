// ignore_for_file: avoid_web_libraries_in_flutter, deprecated_member_use
import 'dart:html' as html;

import 'package:http/http.dart' as http;

Future<bool> shareImageExternally({
  required String url,
  required String fileName,
  String? caption,
}) async {
  try {
    final navigator = html.window.navigator;
    if (url.startsWith('http://') || url.startsWith('https://')) {
      try {
        final response = await http.get(Uri.parse(url));
        if (response.statusCode >= 200 && response.statusCode < 300) {
          final file = html.File(
            [response.bodyBytes],
            fileName.isEmpty ? 'photo.jpg' : fileName,
            {'type': 'image/jpeg'},
          );
          await navigator.share({
            'files': [file],
            'title': fileName,
            if (caption != null && caption.isNotEmpty) 'text': caption,
          });
          return true;
        }
      } catch (_) {}
    }

    await navigator.share({
      'title': fileName,
      if (caption != null && caption.isNotEmpty) 'text': caption,
      if (!url.startsWith('data:')) 'url': url,
    });
    return true;
  } catch (_) {
    return false;
  }
}
