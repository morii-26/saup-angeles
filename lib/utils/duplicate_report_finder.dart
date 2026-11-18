import 'package:cloud_firestore/cloud_firestore.dart';

import '/enum/emergency_type.dart';
import '/enum/report_priority.dart';
import '/enum/report_status.dart';
import '/models/report_model.dart';
import '/services/clock/app_clock.dart';
import '/utils/station_distance.dart';

// These mirror the routing Cloud Function (functions/dedupe.js and
// functions/cluster.js in the mobile project) and the mobile app's own
// constants. Change them together, or the dashboard and the server will
// disagree about what "the same incident" is.

/// How recent an open report of the same type must be to count as the same
/// incident.
const kDuplicateReportWindow = Duration(hours: 1);

/// How close (in meters) two reports must be to count as the same incident.
/// Covers GPS jitter and a reporter who moved a little.
const kDuplicateReportRadiusMeters = 300.0;

/// Cross-user clustering ([ReportModel.nearbyReportCount]): other people's
/// reports count when they are this close in space and time.
const kClusterRadiusMeters = 300.0;
const kClusterWindow = Duration(hours: 1);

/// Picks the earlier report that a new one from the same reporter is probably
/// a repeat of. Used by Log SMS Report, which is the web app's only way of
/// filing a report.
abstract final class DuplicateReportFinder {
  /// Looks through [reports] (the station's live queue) for the newest report
  /// that is from [userID], of the same [type], still open, recent, and near
  /// [location]. Returns null when there is none, and always for a guest
  /// ([userID] empty): the server can only merge reports of one account.
  ///
  /// With [urgent], a lower-priority report (say a non-emergency police
  /// concern) is never matched, so an emergency can't be folded into it. This
  /// is the same rule the server applies.
  ///
  /// [now] defaults to the real time, not the app's adjustable clock, because
  /// report timestamps and the server both use the real one.
  static ReportModel? find({
    required Iterable<ReportModel> reports,
    required String userID,
    required EmergencyType type,
    required GeoPoint location,
    bool urgent = false,
    String? excludeReportID,
    DateTime? now,
  }) {
    if (userID.isEmpty) return null;

    final clock = now ?? AppClock.realNow();
    ReportModel? newest;

    for (final report in reports) {
      if (report.reportID == excludeReportID) continue;
      if (report.userID != userID) continue;
      if (report.emergencyType != type) continue;
      if (report.status == ReportStatus.resolved) continue;
      if (report.isPrank) continue;
      if (report.isMerged || report.sameIncidentAs != null) continue;

      final at = report.location;
      if (at.latitude == 0 && at.longitude == 0) continue; // no location

      if (clock.difference(report.createdAt) > kDuplicateReportWindow) continue;
      if (haversineMeters(location, at) > kDuplicateReportRadiusMeters) continue;

      if (urgent && report.priority.index < ReportPriorityEnum.high.index) {
        continue;
      }

      if (newest == null || report.createdAt.isAfter(newest.createdAt)) {
        newest = report;
      }
    }

    return newest;
  }
}
