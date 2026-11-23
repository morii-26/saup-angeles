import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/models/report_model.dart';
import '/state/selected_incident_state.dart';
import '/viewmodels/report_pagination_viewmodel.dart'
    show liveIncidentReportsProvider;

class SelectedIncidentViewModel extends Notifier<SelectedIncidentState> {
  @override
  SelectedIncidentState build() {
    // The selection is a pin highlight + table row highlight + (for a
    // dispatched report) the followed responder. When the selected report
    // leaves the live incidents (flagged as a prank, resolved, cancelled) its
    // pin is gone, so the selection must go with it: otherwise the state
    // keeps pointing at a report nothing draws any more.
    ref.listen<List<ReportModel>>(liveIncidentReportsProvider, (_, live) {
      final id = state.reportId;
      if (id == null) return;
      if (live.any((r) => r.reportID == id)) return;

      clear();
    });

    return const SelectedIncidentState();
  }

  /// Selects [report] and asks the map to fly to it.
  void focus(ReportModel report) {
    state = SelectedIncidentState(
      reportId: report.reportID,
      latitude: report.location.latitude,
      longitude: report.location.longitude,
      focusToken: state.focusToken + 1,
    );
  }

  /// Selects [report] WITHOUT moving the camera (a tap on its map pin: the
  /// dispatcher is already looking at it). The token is kept, so the map
  /// does not treat this as a "fly to" request.
  void select(ReportModel report) {
    state = SelectedIncidentState(
      reportId: report.reportID,
      latitude: report.location.latitude,
      longitude: report.location.longitude,
      focusToken: state.focusToken,
    );
  }

  /// Clears the highlight (e.g. the dispatcher tapped empty map). Keeps the
  /// token so the map doesn't treat this as a new focus request.
  void clear() {
    if (state.reportId == null) return;

    state = SelectedIncidentState(focusToken: state.focusToken);
  }
}