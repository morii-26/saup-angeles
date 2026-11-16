import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

/// Brand colour of the user pin. Deliberately not red / orange / blue, which
/// the incident pins already use, so it can't be mistaken for a report.
const Color kUserPinColor = Color(0xFF7C3AED);

/// Draws the high-visibility user pin: a large teardrop with a white outline,
/// drop shadow and a white badge holding a person glyph.
///
/// Rendered once (see userPinIconProvider) and reused. The tip of the
/// teardrop is the bottom-centre of the image, which is where a marker
/// anchors by default, so the tip lands exactly on the coordinate.
Future<BitmapDescriptor> buildUserPinIcon({
  Color color = kUserPinColor,
}) async {
  const logicalW = 60.0;
  const logicalH = 78.0;
  const density = 3.0; // render at 3x so it stays sharp on hi-dpi screens

  const cx = logicalW / 2;
  const r = 24.0; // head radius
  const cy = r + 5; // head centre
  const tipY = logicalH - 4;

  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder)..scale(density);

  // Teardrop = circle + two tangent lines meeting at the tip.
  final alpha = math.acos(r / (tipY - cy));
  final head = Rect.fromCircle(center: const Offset(cx, cy), radius: r);
  final pin = Path()
    ..moveTo(cx, tipY)
    ..lineTo(cx + r * math.cos(math.pi / 2 - alpha),
        cy + r * math.sin(math.pi / 2 - alpha))
    ..arcTo(head, math.pi / 2 - alpha, -(2 * math.pi - 2 * alpha), false)
    ..close();

  // Soft shadow.
  canvas.drawPath(
    pin.shift(const Offset(0, 2)),
    Paint()
      ..color = const Color(0x55000000)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3),
  );

  // Body + white outline.
  canvas.drawPath(pin, Paint()..color = color);
  canvas.drawPath(
    pin,
    Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3
      ..strokeJoin = StrokeJoin.round,
  );

  // White badge + person glyph.
  canvas.drawCircle(const Offset(cx, cy), 16, Paint()..color = Colors.white);
  final glyph = TextPainter(
    textDirection: TextDirection.ltr,
    text: TextSpan(
      text: String.fromCharCode(Icons.person.codePoint),
      style: TextStyle(
        fontSize: 24,
        fontFamily: Icons.person.fontFamily,
        package: Icons.person.fontPackage,
        color: color,
      ),
    ),
  )..layout();
  glyph.paint(canvas, Offset(cx - glyph.width / 2, cy - glyph.height / 2));

  final image = await recorder.endRecording().toImage(
        (logicalW * density).round(),
        (logicalH * density).round(),
      );
  final data = await image.toByteData(format: ui.ImageByteFormat.png);

  return BitmapDescriptor.bytes(
    data!.buffer.asUint8List(),
    width: logicalW,
    height: logicalH,
  );
}