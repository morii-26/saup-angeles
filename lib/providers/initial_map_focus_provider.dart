import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/providers/dashboard_map_provider.dart';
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

/// Dashboard map: the top of the same list the dashboard map draws pins for
/// (every live incident of the station that sits inside Angeles City),
/// independent of the Live Incidents tab's filters (filtering there must not
/// change the dashboard). Sharing the list means the camera can never open on
/// an incident the map is not showing.
final dashboardInitialFocusProvider =
    Provider.autoDispose<InitialMapFocus>((ref) {
  final ready = ref.watch(reportProvider.select((s) => s.hasLoaded));
  final pins = ref.watch(dashboardMapReportsProvider);

  return InitialMapFocus(ready: ready, target: pickInitialFocusReport(pins.reports));
});
