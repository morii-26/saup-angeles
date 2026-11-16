/// The incident the dispatcher picked with "Go to pin" in the Live Incidents
/// table. The map reads this to fly to the pin and highlight it; the table
/// reads it to highlight the matching row.
class SelectedIncidentState {
  final String? reportId;

  /// Coordinates are copied here so the map can move immediately, without
  /// having to find the report in whatever list it currently holds.
  final double? latitude;
  final double? longitude;

  /// Bumped on EVERY focus request, even for the same report. Without it,
  /// tapping "Go to pin" again after panning away would look like "no
  /// change" and the camera wouldn't move.
  final int focusToken;

  const SelectedIncidentState({
    this.reportId,
    this.latitude,
    this.longitude,
    this.focusToken = 0,
  });
}