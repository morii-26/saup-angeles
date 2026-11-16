import 'package:web/web.dart' as web;

/// Starts a download of [url]. The file is served with an attachment
/// Content-Disposition, so the browser saves it instead of navigating away.
Future<void> openDownload(String url, String filename) async {
  final anchor = web.document.createElement('a') as web.HTMLAnchorElement
    ..href = url
    ..download = filename
    ..style.display = 'none';

  web.document.body!.append(anchor);
  anchor.click();
  anchor.remove();
}
