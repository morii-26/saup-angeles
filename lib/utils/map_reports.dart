import 'package:google_maps_flutter/google_maps_flutter.dart';

import '/models/report_model.dart';
import '/utils/angeles_city_bounds.dart';

/// True when a pin at ([latitude], [longitude]) can be drawn on a dispatcher
/// map: a real coordinate inside the Angeles City box the camera is locked
/// to.
///
/// NaN and infinity fail the box comparison, and (0, 0) lies far outside the
/// box, so a missing or garbage location is rejected here too. A pin outside
/// the box could never be seen anyway (the camera cannot pan there), but its
/// accuracy circle could bleed in at the edge.
bool isMappablePoint(double latitude, double longitude) =>
    AngelesCityBounds.contains(LatLng(latitude, longitude));

/// [isMappablePoint] for the spot where [report]'s pin is drawn: the newest
/// follow-up location when there is one, else the original pin (see
/// [ReportModel.currentLocation]). The same point the map draws, centres on
/// and frames.
bool isMappableReport(ReportModel report) {
  final point = report.currentLocation;

  return isMappablePoint(point.latitude, point.longitude);
}
