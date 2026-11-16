import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:pdf/widgets.dart' as pw;

/// Outcome of fetching one image for the PDF. Exactly one of [image] and
/// [error] is set, so a single broken attachment can never fail the export:
/// the PDF shows a placeholder card with [error] instead.
class PdfImageLoadResult {
  final pw.MemoryImage? image;

  /// Short, human-readable reason, printed on the placeholder card.
  final String? error;

  const PdfImageLoadResult.ok(pw.MemoryImage this.image) : error = null;
  const PdfImageLoadResult.failed(String this.error) : image = null;

  bool get isOk => image != null;
}

/// Downloads image bytes (Firebase Storage download URLs or any https URL)
/// and turns them into [pw.MemoryImage]s.
///
/// Kept apart from ReportPdfService so the service stays "data in, bytes out"
/// and tests can inject a fake [http.Client].
///
/// FLUTTER WEB: this is a cross-origin XHR/fetch, not an <img> tag, so the
/// Storage bucket must allow your site's origin through CORS (see cors.json).
/// Without it every download fails with a generic ClientException, which is
/// reported here as a CORS hint.
class PdfImageLoader {
  /// Larger files are not embedded (they would bloat the PDF and the tab's
  /// memory); the PDF links to them instead.
  static const int maxBytes = 12 * 1024 * 1024;

  static const Duration timeout = Duration(seconds: 25);

  final http.Client _client;
  final bool _ownsClient;

  PdfImageLoader({http.Client? client})
      : _client = client ?? http.Client(),
        _ownsClient = client == null;

  /// Never throws.
  Future<PdfImageLoadResult> load(String url) async {
    final uri = Uri.tryParse(url.trim());

    if (uri == null || !(uri.isScheme('https') || uri.isScheme('http'))) {
      return const PdfImageLoadResult.failed('Not a downloadable web address');
    }

    final Uint8List bytes;

    try {
      final response = await _client.get(uri).timeout(timeout);

      if (response.statusCode != 200) {
        return PdfImageLoadResult.failed(
          'Download failed (HTTP ${response.statusCode})',
        );
      }

      bytes = response.bodyBytes;
    } on TimeoutException {
      return const PdfImageLoadResult.failed('Download timed out');
    } on http.ClientException catch (e) {
      debugPrint('PDF image download failed for $url: $e');

      return PdfImageLoadResult.failed(
        kIsWeb
            ? 'Download blocked by the browser (check Firebase Storage CORS)'
            : 'Download failed',
      );
    } catch (e) {
      debugPrint('PDF image download failed for $url: $e');

      return const PdfImageLoadResult.failed('Download failed');
    }

    if (bytes.isEmpty) return const PdfImageLoadResult.failed('Empty file');

    if (bytes.length > maxBytes) {
      final mb = (bytes.length / (1024 * 1024)).toStringAsFixed(1);

      return PdfImageLoadResult.failed('Too large to embed ($mb MB)');
    }

    try {
      // JPEG is embedded as-is; PNG/GIF/BMP/WebP are decoded by the `image`
      // package inside MemoryImage. HEIC and other formats throw here.
      return PdfImageLoadResult.ok(pw.MemoryImage(bytes));
    } catch (e) {
      debugPrint('PDF image decode failed for $url: $e');

      return const PdfImageLoadResult.failed('Unsupported image format');
    }
  }

  /// Runs [task] over [items], at most [concurrency] at a time, so a report
  /// with many photos neither opens dozens of connections at once nor
  /// downloads them one by one.
  static Future<void> forEachPooled<T>(
    List<T> items,
    int concurrency,
    Future<void> Function(T item) task,
  ) async {
    var next = 0;

    Future<void> worker() async {
      while (true) {
        final index = next++;

        if (index >= items.length) return;

        await task(items[index]);
      }
    }

    final workers = concurrency < items.length ? concurrency : items.length;

    await Future.wait([for (var i = 0; i < workers; i++) worker()]);
  }

  void dispose() {
    if (_ownsClient) _client.close();
  }
}
