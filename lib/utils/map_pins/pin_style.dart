import 'package:flutter/material.dart';

import '/enum/emergency_type.dart';

/// Every generated pin is drawn on the same 60 x 78 logical canvas as the
/// user pin, at 3x so it stays sharp on hi-dpi screens.
const double kPinLogicalW = 60;
const double kPinLogicalH = 78;
const double kPinDensity = 3;

/// A selected pin is drawn this much bigger (and gets a dark outer ring).
const double kSelectedPinScale = 1.25;

/// The pin tip sits 4 logical px above the bottom edge of the image (room for
/// the outline and shadow). Passing this as the marker's `anchor` puts the
/// tip exactly on the coordinate; the default (0.5, 1.0) is 4 px low.
const Offset kPinAnchor = Offset(0.5, (kPinLogicalH - 4) / kPinLogicalH);

const Color kSelectedRingColor = Color(0xFF111827);
const Color kInactiveStationColor = Color(0xFF9CA3AF);
const Color kHeadquartersBadgeColor = Color(0xFFF59E0B);

/// Dispatcher map palette. Matches the colours the dispatcher map already
/// used for report pins (medical red, fire orange, police blue), and stays
/// clear of the user pin's violet.
Color dispatcherIncidentColor(EmergencyType type) {
  switch (type) {
    case EmergencyType.medical:
      return Colors.red;
    case EmergencyType.fire:
      return Colors.orange;
    case EmergencyType.police:
      return const Color.fromARGB(255, 39, 98, 176);
  }
}

/// Glyph inside an INCIDENT pin.
IconData incidentGlyph(EmergencyType type) {
  switch (type) {
    case EmergencyType.medical:
      return Icons.medical_services;
    case EmergencyType.fire:
      return Icons.local_fire_department;
    case EmergencyType.police:
      return Icons.local_police;
  }
}

/// Glyph inside a STATION pin. Medical uses a hospital here (the incident
/// pin uses a medical bag), so the two read differently at a glance even
/// before you notice the different silhouette.
IconData stationGlyph(EmergencyType type) {
  switch (type) {
    case EmergencyType.medical:
      return Icons.local_hospital;
    case EmergencyType.fire:
      return Icons.local_fire_department;
    case EmergencyType.police:
      return Icons.local_police;
  }
}

/// What kind of place a station pin marks.
enum StationKind { station, headquarters, facility }
