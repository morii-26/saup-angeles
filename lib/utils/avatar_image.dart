import 'dart:typed_data';
import 'dart:ui' as ui;

/// Largest side, in pixels, of a stored avatar. Anything bigger is scaled
/// down; smaller images are left alone.
const int kAvatarMaxDimension = 512;

/// Decodes any image the browser/engine can read (PNG, JPEG, WebP, GIF, ...)
/// and re-encodes it as a PNG no larger than [maxDimension] on its longest
/// side. This is what lets every avatar live at `profile_pictures/{uid}.png`
/// regardless of what the dispatcher picked, and keeps uploads small.
///
/// Throws [FormatException] when the bytes aren't a readable image.
Future<Uint8List> toAvatarPng(
  Uint8List bytes, {
  int maxDimension = kAvatarMaxDimension,
}) async {
  try {
    // First pass: find out how big the original is.
    final probeCodec = await ui.instantiateImageCodec(bytes);
    final probeFrame = await probeCodec.getNextFrame();
    final width = probeFrame.image.width;
    final height = probeFrame.image.height;
    probeFrame.image.dispose();
    probeCodec.dispose();

    // Second pass: decode at the final size (only when it needs shrinking).
    final longest = width > height ? width : height;
    final scale = longest > maxDimension ? maxDimension / longest : 1.0;

    final codec = await ui.instantiateImageCodec(
      bytes,
      targetWidth: (width * scale).round(),
      targetHeight: (height * scale).round(),
    );
    final frame = await codec.getNextFrame();
    final data = await frame.image.toByteData(format: ui.ImageByteFormat.png);
    frame.image.dispose();
    codec.dispose();

    if (data == null) throw const FormatException('Could not encode image.');

    return data.buffer.asUint8List();
  } on FormatException {
    rethrow;
  } catch (e) {
    throw FormatException('Unreadable image: $e');
  }
}