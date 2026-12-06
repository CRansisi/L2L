// ignore_for_file: avoid_web_libraries_in_flutter, deprecated_member_use
import 'dart:async';
import 'dart:convert';
import 'dart:html' as html;
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import 'document_service_types.dart';

/// Opens a browser file picker for documents and returns the chosen file bytes.
Future<PickedDocument?> pickDocumentFile() async {
  final input = html.FileUploadInputElement()
    ..accept =
        '.pdf,.doc,.docx,.xls,.xlsx,.ppt,.pptx,.txt,.csv,.json,.md,.rtf,.zip,application/*,text/*'
    ..multiple = false;

  final completer = Completer<PickedDocument?>();
  late final StreamSubscription<html.Event> changeSub;
  late final StreamSubscription<html.Event> focusSub;
  var filePicked = false;

  void finish(PickedDocument? doc) {
    if (completer.isCompleted) {
      return;
    }
    changeSub.cancel();
    focusSub.cancel();
    input.remove();
    completer.complete(doc);
  }

  changeSub = input.onChange.listen((_) async {
    filePicked = true;
    final files = input.files;
    if (files == null || files.isEmpty) {
      finish(null);
      return;
    }
    final file = files.first;
    final reader = html.FileReader();
    reader.onError.listen((_) => finish(null));
    reader.onLoadEnd.listen((_) {
      final result = reader.result;
      Uint8List? bytes;
      if (result is Uint8List) {
        bytes = result;
      } else if (result is ByteBuffer) {
        bytes = result.asUint8List();
      } else if (result is List<int>) {
        bytes = Uint8List.fromList(result);
      }
      if (bytes == null) {
        finish(null);
        return;
      }
      final name = file.name.trim().isEmpty ? 'document' : file.name.trim();
      final mime = file.type.trim().isNotEmpty
          ? file.type.trim()
          : inferDocumentMimeType(name);
      finish(PickedDocument(bytes: bytes, fileName: name, mimeType: mime));
    });
    reader.readAsArrayBuffer(file);
  });

  // Resolves cleanly if the user dismisses the native browser file dialog.
  focusSub = html.window.onFocus.listen((_) {
    Future<void>.delayed(const Duration(milliseconds: 500), () {
      if (!filePicked && !completer.isCompleted) {
        finish(null);
      }
    });
  });

  input.style.display = 'none';
  html.document.body?.append(input);
  input.click();
  return completer.future;
}

/// Opens a document attachment in a new browser tab, falling back to download.
Future<bool> openDocumentAttachment({
  required String url,
  required String fileName,
  String? mimeType,
}) async {
  try {
    final safeName =
        fileName.trim().isEmpty ? 'document' : fileName.trim();
    Uint8List? bytes;
    var resolvedMime = (mimeType ?? '').trim();

    if (url.startsWith('data:')) {
      final comma = url.indexOf(',');
      if (comma == -1) {
        return false;
      }
      final header = url.substring(5, comma);
      if (resolvedMime.isEmpty) {
        final semi = header.indexOf(';');
        final candidate = (semi == -1 ? header : header.substring(0, semi))
            .trim();
        if (candidate.isNotEmpty) {
          resolvedMime = candidate;
        }
      }
      bytes = base64Decode(url.substring(comma + 1));
    } else {
      final response = await http.get(Uri.parse(url));
      if (response.statusCode >= 200 && response.statusCode < 300) {
        bytes = response.bodyBytes;
        if (resolvedMime.isEmpty) {
          final ct = response.headers['content-type'];
          if (ct != null && ct.trim().isNotEmpty) {
            resolvedMime = ct.split(';').first.trim();
          }
        }
      } else {
        html.window.open(url, '_blank');
        return true;
      }
    }

    if (resolvedMime.isEmpty) {
      resolvedMime = inferDocumentMimeType(safeName);
    }

    final blob = html.Blob(<Uint8List>[bytes], resolvedMime);
    final objectUrl = html.Url.createObjectUrlFromBlob(blob);
    final inlinePreviewable = resolvedMime == 'application/pdf' ||
        resolvedMime.startsWith('text/') ||
        resolvedMime.startsWith('image/');
    if (inlinePreviewable) {
      html.window.open(objectUrl, '_blank');
    } else {
      final anchor = html.AnchorElement(href: objectUrl)
        ..setAttribute('download', safeName)
        ..style.display = 'none';
      html.document.body?.append(anchor);
      anchor.click();
      anchor.remove();
    }
    Timer(const Duration(minutes: 2), () {
      html.Url.revokeObjectUrl(objectUrl);
    });
    return true;
  } catch (_) {
    return false;
  }
}
