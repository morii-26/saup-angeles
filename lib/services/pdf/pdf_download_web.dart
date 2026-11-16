import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

/// Saves [bytes] as [filename] using a Blob URL and a temporary `<a download>`.
///
/// This does not depend on `Printing.sharePdf`, so any failure here is a plain
/// browser/DOM error that [ReportPdfService] can report to the user.
Future<void> savePdfBytes(Uint8List bytes, String filename) async {
  final blob = web.Blob(
    <JSAny>[bytes.toJS].toJS,
    web.BlobPropertyBag(type: 'application/pdf'),
  );
  final url = web.URL.createObjectURL(blob);

  try {
    final anchor = web.document.createElement('a') as web.HTMLAnchorElement
      ..href = url
      ..download = filename
      ..style.display = 'none';

    web.document.body!.append(anchor);
    anchor.click();
    anchor.remove();
  } finally {
    // Give the browser time to start the download before the URL is freed.
    Timer(const Duration(seconds: 30), () => web.URL.revokeObjectURL(url));
  }
}