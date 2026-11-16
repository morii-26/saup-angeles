import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

import '/enum/emergency_type.dart';
import '/enum/report_priority.dart';
import '/utils/report_priority_style.dart';
import 'pin_canvas.dart';
import 'pin_style.dart';

/// Incident report pin: the user pin's teardrop, coloured by department,
/// with a department glyph in the white badge and (optionally) a small
/// priority dot on the upper-right edge of the head.
///
/// The priority dot reuses [priorityColor], so it matches the priority chips
/// elsewhere in the app. Critical gets an exclamation mark inside the dot so
/// it still reads without relying on colour alone.
Future<BitmapDescriptor> buildIncidentPinIcon({
  required EmergencyType type,
  required Color color,
  ReportPriorityEnum? priority,
  bool selected = false,
}) {
  final pin = PinCanvas.teardrop();

  return PinCanvas.render(
    scale: selected ? kSelectedPinScale : 1,
    draw: (canvas) {
      PinCanvas.shadow(canvas, pin);
      PinCanvas.body(canvas, pin, color, selected: selected);

      // White badge + department glyph.
      const center = Offset(PinCanvas.cx, PinCanvas.headCy);
      canvas.drawCircle(center, 16, Paint()..color = Colors.white);
      PinCanvas.glyph(canvas, incidentGlyph(type), center, 24, color);

      if (priority != null) {
        // 45 degrees up-right on the edge of the head.
        const dotCenter = Offset(
          PinCanvas.cx + PinCanvas.headR * 0.7071,
          PinCanvas.headCy - PinCanvas.headR * 0.7071,
        );

        PinCanvas.dot(
          canvas,
          dotCenter,
          7,
          priorityColor(priority),
          icon: priority == ReportPriorityEnum.critical
              ? Icons.priority_high
              : null,
        );
      }
    },
  );
}
