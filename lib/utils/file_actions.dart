import 'dart:js_interop';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:web/web.dart' as web;

/// Opens [url] in a new browser tab (the browser's own PDF / image viewer).
void openUrlInNewTab(String url) {
  web.window.open(url, '_blank');
}

/// Saves the file at [url] to the person's computer under [fileName].
///
/// A plain `<a download>` is ignored by browsers for a file on another site
/// (Firebase Storage), so the bytes are fetched first and saved from a Blob.
/// If that fails (offline, or the bucket blocks the request), the file opens
/// in a new tab instead, where the browser's own Save option still works.
///
/// Returns true when the file was saved, false when it fell back to a tab.
Future<bool> downloadUrl(String url, String fileName) async {
  final uri = Uri.tryParse(url);

  if (uri == null) return false;

  try {
    final response = await http.get(uri);

    if (response.statusCode != 200) {
      throw StateError('HTTP ${response.statusCode}');
    }

    final blob = web.Blob(
      <JSAny>[response.bodyBytes.toJS].toJS,
      web.BlobPropertyBag(
        type: response.headers['content-type'] ?? 'application/octet-stream',
      ),
    );
    final objectUrl = web.URL.createObjectURL(blob);

    try {
      final anchor = web.document.createElement('a') as web.HTMLAnchorElement
        ..href = objectUrl
        ..download = fileName
        ..style.display = 'none';

      web.document.body!.append(anchor);
      anchor.click();
      anchor.remove();
    } finally {
      // Give the browser time to start the download before the URL is freed.
      Future<void>.delayed(
        const Duration(seconds: 30),
        () => web.URL.revokeObjectURL(objectUrl),
      );
    }

    return true;
  } catch (error) {
    debugPrint('downloadUrl: could not save $url, opening a tab: $error');
    openUrlInNewTab(url);

    return false;
  }
}
