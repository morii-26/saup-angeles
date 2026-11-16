import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

import '/enum/emergency_type.dart';
import 'pin_canvas.dart';
import 'pin_style.dart';

/// Emergency-service station pin. Deliberately a different silhouette from
/// incident pins (rounded square with a pointer, not a teardrop) so a
/// building never reads as an incident on a map that shows both.
///
///  * [color]      the department colour; ignored when [isActive] is false.
///  * [isActive]   inactive stations are drawn grey with a muted glyph.
///  * [kind]       headquarters get a gold star badge; facilities use a
///                 building glyph instead of the department glyph.
Future<BitmapDescriptor> buildStationPinIcon({
  required EmergencyType type,
  required Color color,
  bool isActive = true,
  StationKind kind = StationKind.station,
  bool selected = false,
}) {
  final fill = isActive ? color : kInactiveStationColor;
  final pin = PinCanvas.shield();

  return PinCanvas.render(
    scale: selected ? kSelectedPinScale : 1,
    draw: (canvas) {
      PinCanvas.shadow(canvas, pin);
      PinCanvas.body(canvas, pin, fill, selected: selected);

      // White rounded-square badge holding the glyph.
      const center = Offset(PinCanvas.cx, 30);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(center: center, width: 36, height: 36),
          const Radius.circular(9),
        ),
        Paint()..color = Colors.white,
      );

      PinCanvas.glyph(
        canvas,
        kind == StationKind.facility ? Icons.business : stationGlyph(type),
        center,
        26,
        fill,
      );

      if (kind == StationKind.headquarters) {
        PinCanvas.dot(
          canvas,
          const Offset(50, 10),
          6,
          kHeadquartersBadgeColor,
          icon: Icons.star,
          iconSize: 12,
        );
      }
    },
  );
}
