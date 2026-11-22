import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/utils/initial_map_focus.dart';
import '/viewmodels/report_pagination_viewmodel.dart';
import '/viewmodels/reports_viewmodel.dart';

/// Live Incidents tab map: the top of the same list the map draws pins for
/// (pending / accepted / dispatched / onScene / held, narrowed by this tab's
/// own status and priority filters), so the camera never opens on an incident
/// the map is hiding.
final liveIncidentsInitialFocusProvider =
    Provider.autoDispose<InitialMapFocus>((ref) {
  final ready = ref.watch(reportProvider.select((s) => s.hasLoaded));
  final live = ref.watch(activeReportsProvider);

  return InitialMapFocus(ready: ready, target: pickInitialFocusReport(live));
});

/// Dashboard map: every live incident of the station, independent of the Live
/// Incidents tab's filters (filtering there must not change the dashboard).
final dashboardInitialFocusProvider =
    Provider.autoDispose<InitialMapFocus>((ref) {
  final ready = ref.watch(reportProvider.select((s) => s.hasLoaded));
  final reports = ref.watch(reportProvider.select((s) => s.reports));

  final live = reports.where((r) => liveReportStatuses.contains(r.status));

  return InitialMapFocus(ready: ready, target: pickInitialFocusReport(live));
});