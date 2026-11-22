import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

import '/models/report_model.dart';
import '/utils/admin/department_style.dart';

/// Largest accuracy radius that is drawn, in metres. A phone that could only
/// place itself from a cell tower reports several kilometres; drawn at true
/// size that would blanket the whole city on the map, so the circle stops at
/// this size. The number shown in text (see [formatAccuracy]) is never capped.
const double kMaxAccuracyRadiusMeters = 2000;

/// "±12 m" under a kilometre, "±1.4 km" above it.
String formatAccuracy(double meters) {
  if (meters < 1000) return '±${meters.round()} m';

  return '±${(meters / 1000).toStringAsFixed(1)} km';
}

/// The radius to draw for [report], in metres, or null when it has no usable
/// `locationAccuracy` (then no circle is drawn).
double? accuracyRadiusFor(ReportModel report) {
  final meters = report.locationAccuracy;

  if (meters == null) return null;

  return meters > kMaxAccuracyRadiusMeters ? kMaxAccuracyRadiusMeters : meters;
}

/// One translucent circle per report that carries a `locationAccuracy`,
/// centred on the report's pin and sized to that accuracy, in the colour of
/// the report's department. The report with [selectedId] is drawn stronger.
///
/// The same function feeds the dispatcher map and the Super Admin map, so the
/// two always agree. Circles never consume taps: a tap on one reaches the map
/// (clearing the selection) exactly like a tap on empty ground, and the pin's
/// own tap still works because markers draw above circles.
Set<Circle> buildAccuracyCircles(
  Iterable<ReportModel> reports, {
  String? selectedId,
}) {
  final circles = <Circle>{};

  for (final report in reports) {
    final radius = accuracyRadiusFor(report);

    if (radius == null) continue;

    final color = report.emergencyType.color;
    final selected = report.reportID == selectedId;

    circles.add(
      Circle(
        circleId: CircleId('accuracy_${report.reportID}'),
        center: LatLng(report.currentLocation.latitude, report.currentLocation.longitude),
        radius: radius,
        fillColor: color.withValues(alpha: selected ? 0.24 : 0.12),
        strokeColor: color.withValues(alpha: selected ? 0.9 : 0.55),
        strokeWidth: selected ? 2 : 1,
        zIndex: selected ? 1 : 0,
      ),
    );
  }

  return circles;
}
