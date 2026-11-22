import 'package:google_maps_flutter/google_maps_flutter.dart';

import '/models/report_model.dart';
import '/utils/angeles_city_bounds.dart';
import '/utils/report_sorting.dart';

/// What a map should do the first time it is shown.
///
/// [ready] is false until the reports stream has delivered its first snapshot.
/// A map must not decide anything before then: "no incidents yet" and "not
/// loaded yet" look the same in an empty list.
///
/// Once [ready], [target] is the incident to centre on, or null when there is
/// nothing to focus (the map then simply stays on its default view).
class InitialMapFocus {
  const InitialMapFocus({required this.ready, this.target});

  /// Nothing known yet.
  static const waiting = InitialMapFocus(ready: false);

  final bool ready;
  final ReportModel? target;

  /// Where the camera should go: the pin's position (the newest follow-up
  /// location when there is one), which is also where the map draws it.
  LatLng? get point {
    final t = target;
    if (t == null) return null;

    final p = t.currentLocation;

    return LatLng(p.latitude, p.longitude);
  }

  // Equality on what the camera acts on, so the provider does not push a new
  // value (and rebuild the map's parent) for every unrelated report update.
  @override
  bool operator ==(Object other) =>
      other is InitialMapFocus &&
      other.ready == ready &&
      other.target?.reportID == target?.reportID &&
      other.point == point;

  @override
  int get hashCode => Object.hash(ready, target?.reportID, point);
}

/// The incident a map should open on: highest priority first (Critical, High,
/// Medium, Low) and, within that priority, the latest by `createdAt`.
///
/// It uses [compareByPriorityThenNewest], the same comparator that orders the
/// Live Incidents and Reports tables, so the map and the table's first row
/// can never disagree. The input does not need to be sorted, and may be empty
/// (returns null).
///
/// Callers pass only the reports that count as live; this function does not
/// look at status. It does skip incidents whose pin lies outside the Angeles
/// City box: the camera is locked to that box, so flying to one would land
/// on a clamped edge with no pin in view. The next best incident wins.
ReportModel? pickInitialFocusReport(Iterable<ReportModel> reports) {
  ReportModel? best;

  for (final report in reports) {
    final p = report.currentLocation;

    if (!AngelesCityBounds.contains(LatLng(p.latitude, p.longitude))) continue;

    if (best == null || compareByPriorityThenNewest(report, best) < 0) {
      best = report;
    }
  }

  return best;
}