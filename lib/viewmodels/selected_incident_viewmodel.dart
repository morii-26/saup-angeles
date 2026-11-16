import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/models/report_model.dart';
import '/state/selected_incident_state.dart';

class SelectedIncidentViewModel extends Notifier<SelectedIncidentState> {
  @override
  SelectedIncidentState build() => const SelectedIncidentState();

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