import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/utils/report_proximity.dart';
import '/viewmodels/report_pagination_viewmodel.dart'
    show liveIncidentReportsProvider;

/// Report density for the Live Incidents table: reportID -> how many OTHER
/// people reported the same kind of incident nearby (same type, within 300 m,
/// in the last hour).
///
/// The count is computed by the routing Cloud Function and stored on each
/// report (`nearbyReportCount`), so this only reads it: a cluster stays a
/// cluster whatever filter is on or page is open, and an earlier report is
/// updated when a new neighbour arrives. Recomputed only when the reports
/// change.
final reportProximityProvider = Provider<Map<String, ProximityInfo>>((ref) {
  final live = ref.watch(liveIncidentReportsProvider);

  return {for (final r in live) r.reportID: proximityFor(r)};
});
