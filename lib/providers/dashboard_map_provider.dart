import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/models/report_model.dart';
import '/utils/map_reports.dart';
import '/utils/report_sorting.dart';
import '/viewmodels/report_pagination_viewmodel.dart' show liveReportStatuses;
import '/viewmodels/reports_viewmodel.dart';

/// What the dashboard map draws: the station's live incidents that can be
/// shown inside Angeles City.
///
/// Equality compares only what a pin (or its accuracy circle, or the "All
/// Incidents" framing) is made from, so a report update that changes none of
/// that (a dispatcher note, an ETA tick, a media upload) yields an EQUAL
/// value. Riverpod then does not notify, the map is not rebuilt and no
/// markers are recreated. A pin appears, moves, restyles or disappears only
/// when the incident really changed.
@immutable
class DashboardMapReports {
  DashboardMapReports({required this.reports, required this.outsideCity})
      : _signature = [for (final r in reports) _pinKey(r)];

  /// Live incidents with a usable location inside the city, ordered Critical,
  /// High, Medium, Low and newest first within a priority (the Live Incidents
  /// order).
  final List<ReportModel> reports;

  /// Live incidents left off the map because their location is missing or
  /// outside Angeles City. They are still in the incidents table.
  final int outsideCity;

  final List<Object> _signature;

  /// Everything MapWidget reads from a report to draw its pin and circle,
  /// handle its tap, and count it in "All Incidents".
  static Object _pinKey(ReportModel r) {
    final p = r.currentLocation;

    return (
      r.reportID,
      r.emergencyType,
      r.priority,
      r.status,
      p.latitude,
      p.longitude,
      r.locationAccuracy,
      r.referenceNumber,
      r.assignedTo,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is DashboardMapReports &&
      other.outsideCity == outsideCity &&
      listEquals(other._signature, _signature);

  @override
  int get hashCode => Object.hash(outsideCity, Object.hashAll(_signature));
}

/// Live incidents for the dashboard map, straight from the station's reports
/// stream (the same one Live Incidents uses), so a new, re-prioritised,
/// resolved or cancelled incident appears, changes or clears at once.
///
/// Same statuses as the Live Incidents tab (pending, accepted, dispatched,
/// on scene, held), but independent of that tab's filters: filtering there
/// must not change the dashboard.
final dashboardMapReportsProvider =
    Provider.autoDispose<DashboardMapReports>((ref) {
  final reports = ref.watch(reportProvider.select((s) => s.reports));

  final live =
      reports.where((r) => liveReportStatuses.contains(r.status)).toList();
  final mappable = live.where(isMappableReport).toList();

  return DashboardMapReports(
    reports: sortByPriorityThenNewest(mappable),
    outsideCity: live.length - mappable.length,
  );
});
