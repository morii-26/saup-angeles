import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

import 'pin_style.dart';

/// Shared drawing primitives for every generated pin. The teardrop path,
/// shadow, white outline and glyph badge are the same recipe as
/// buildUserPinIcon; only the body shape and the badge contents change.
abstract final class PinCanvas {
  static const double cx = kPinLogicalW / 2;

  // Teardrop geometry (identical to the user pin).
  static const double headR = 24;
  static const double headCy = headR + 5;
  static const double tipY = kPinLogicalH - 4;

  /// Circle + two tangent lines meeting at the tip.
  static Path teardrop() {
    final alpha = math.acos(headR / (tipY - headCy));
    final head = Rect.fromCircle(
      center: const Offset(cx, headCy),
      radius: headR,
    );

    return Path()
      ..moveTo(cx, tipY)
      ..lineTo(
        cx + headR * math.cos(math.pi / 2 - alpha),
        headCy + headR * math.sin(math.pi / 2 - alpha),
      )
      ..arcTo(head, math.pi / 2 - alpha, -(2 * math.pi - 2 * alpha), false)
      ..close();
  }

  /// Rounded square with a pointer underneath. One closed path (no boolean
  /// path ops), traced counter-clockwise on screen, so every corner is a
  /// `clockwise: false` arc.
  static Path shield() {
    const left = 5.0, right = 55.0, top = 5.0, bottom = 55.0, r = 13.0;
    const notch = 9.0;

    return Path()
      ..moveTo(cx, tipY)
      ..lineTo(cx + notch, bottom)
      ..lineTo(right - r, bottom)
      ..arcToPoint(
        const Offset(right, bottom - r),
        radius: const Radius.circular(r),
        clockwise: false,
      )
      ..lineTo(right, top + r)
      ..arcToPoint(
        const Offset(right - r, top),
        radius: const Radius.circular(r),
        clockwise: false,
      )
      ..lineTo(left + r, top)
      ..arcToPoint(
        const Offset(left, top + r),
        radius: const Radius.circular(r),
        clockwise: false,
      )
      ..lineTo(left, bottom - r)
      ..arcToPoint(
        const Offset(left + r, bottom),
        radius: const Radius.circular(r),
        clockwise: false,
      )
      ..lineTo(cx - notch, bottom)
      ..close();
  }

  static void shadow(Canvas canvas, Path path) {
    canvas.drawPath(
      path.shift(const Offset(0, 2)),
      Paint()
        ..color = const Color(0x55000000)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3),
    );
  }

  /// Fill + white outline. A selected pin gets a dark ring around the white
  /// outline so it stands out from its neighbours.
  static void body(
    Canvas canvas,
    Path path,
    Color fill, {
    bool selected = false,
  }) {
    if (selected) {
      canvas.drawPath(
        path,
        Paint()
          ..color = kSelectedRingColor
          ..style = PaintingStyle.stroke
          ..strokeWidth = 7
          ..strokeJoin = StrokeJoin.round,
      );
    }

    canvas.drawPath(path, Paint()..color = fill);
    canvas.drawPath(
      path,
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..strokeJoin = StrokeJoin.round,
    );
  }

  /// Draws an icon-font glyph centred on [center].
  static void glyph(
    Canvas canvas,
    IconData icon,
    Offset center,
    double size,
    Color color,
  ) {
    final painter = TextPainter(
      textDirection: TextDirection.ltr,
      text: TextSpan(
        text: String.fromCharCode(icon.codePoint),
        style: TextStyle(
          fontSize: size,
          fontFamily: icon.fontFamily,
          package: icon.fontPackage,
          color: color,
        ),
      ),
    )..layout();

    painter.paint(
      canvas,
      Offset(center.dx - painter.width / 2, center.dy - painter.height / 2),
    );
    painter.dispose();
  }

  /// A small round badge: white ring, coloured fill. Optional glyph inside.
  static void dot(
    Canvas canvas,
    Offset center,
    double radius,
    Color fill, {
    IconData? icon,
    double iconSize = 11,
  }) {
    canvas.drawCircle(center, radius + 2.5, Paint()..color = Colors.white);
    canvas.drawCircle(center, radius, Paint()..color = fill);

    if (icon != null) {
      glyph(canvas, icon, center, iconSize, Colors.white);
    }
  }

  /// Records [draw] on the shared canvas and returns it as a map icon.
  /// [scale] enlarges the whole pin (used for the selected state).
  static Future<BitmapDescriptor> render({
    double scale = 1,
    required void Function(Canvas canvas) draw,
  }) async {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder)..scale(kPinDensity * scale);

    draw(canvas);

    final picture = recorder.endRecording();
    final image = await picture.toImage(
      (kPinLogicalW * kPinDensity * scale).round(),
      (kPinLogicalH * kPinDensity * scale).round(),
    );
    final data = await image.toByteData(format: ui.ImageByteFormat.png);

    picture.dispose();
    image.dispose();

    if (data == null) {
      throw StateError('Could not encode the map pin image.');
    }

    return BitmapDescriptor.bytes(
      data.buffer.asUint8List(),
      width: kPinLogicalW * scale,
      height: kPinLogicalH * scale,
    );
  }
}
