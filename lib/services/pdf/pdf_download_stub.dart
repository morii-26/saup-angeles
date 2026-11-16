import 'dart:typed_data';

import 'package:printing/printing.dart';

/// Non-web fallback: opens the platform share sheet.
Future<void> savePdfBytes(Uint8List bytes, String filename) async {
  await Printing.sharePdf(bytes: bytes, filename: filename);
}