import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

import 'pin_canvas.dart';
import 'pin_style.dart';

/// Responder badge colour. Deliberately not red / orange / blue (the incident
/// pins) or violet (the station pin), so a responder can never be mistaken
/// for a report or for the station.
const Color kResponderPinColor = Color(0xFF0F766E);

/// The responder badge is a circle, so it anchors on its centre (the report
/// teardrop anchors on its tip, see kPinAnchor).
const Offset kResponderPinAnchor = Offset(0.5, 0.5);

const double kResponderPinSize = 64;

/// Draws the responder / unit badge: a ROUND badge (the report pin is a
/// teardrop, so the two differ by silhouette as well as by colour) with a
/// soft halo, a white ring and a responder glyph.
///
/// Rendered once (see responderPinIconProvider) and reused. It sits on the
/// responder's coordinate by its centre, which suits a moving unit.
Future<BitmapDescriptor> buildResponderPinIcon({
  Color color = kResponderPinColor,
}) async {
  const size = kResponderPinSize;
  const center = Offset(size / 2, size / 2);

  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder)..scale(kPinDensity);

  // Soft halo: reads as "live" and keeps the badge visible on satellite.
  canvas.drawCircle(
    center,
    30,
    Paint()..color = color.withValues(alpha: 0.22),
  );

  // Shadow.
  canvas.drawCircle(
    center.translate(0, 2),
    23,
    Paint()
      ..color = const Color(0x55000000)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3),
  );

  // White ring, coloured body, white badge, glyph.
  canvas.drawCircle(center, 23, Paint()..color = Colors.white);
  canvas.drawCircle(center, 19, Paint()..color = color);
  canvas.drawCircle(center, 13.5, Paint()..color = Colors.white);
  PinCanvas.glyph(canvas, Icons.support_agent, center, 20, color);

  final picture = recorder.endRecording();
  final image = await picture.toImage(
    (size * kPinDensity).round(),
    (size * kPinDensity).round(),
  );
  final data = await image.toByteData(format: ui.ImageByteFormat.png);

  picture.dispose();
  image.dispose();

  if (data == null) {
    throw StateError('Could not encode the responder pin image.');
  }

  return BitmapDescriptor.bytes(
    data.buffer.asUint8List(),
    width: size,
    height: size,
  );
}
