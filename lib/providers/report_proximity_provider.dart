import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/utils/report_proximity.dart';
import '/viewmodels/report_pagination_viewmodel.dart';
import '/viewmodels/reports_viewmodel.dart';

/// Report density for the Live Incidents table: reportID -> how many other
/// live reports are within 100 m.
///
/// Computed over ALL live reports, not the filtered or paged list the table
/// shows, so a cluster stays a cluster whatever filter is on or page is open.
/// Recomputed only when the reports change.
final reportProximityProvider = Provider<Map<String, ProximityInfo>>((ref) {
  final reports = ref.watch(reportProvider.select((s) => s.reports));

  return computeProximity(
    reports.where((r) => liveReportStatuses.contains(r.status)),
  );
});
