/// The three states a responder can be in on the dashboards. Every place that
/// shows or counts availability (the Responders table, the summary cards, the
/// details dialog, sorting) reads [ResponderModel.availability], so they can
/// never disagree.
enum ResponderAvailability {
  /// Not clocked in: switched off duty (by a dispatcher or the shift
  /// schedule), or the account is deactivated. Not offered for dispatch.
  offDuty('Off Duty', 'Not clocked in, or the account is deactivated'),

  /// Clocked in and free: can be offered for a dispatch right now.
  onDuty('On Duty', 'Clocked in and available for dispatch'),

  /// Sent to an incident and not yet released. Wins over the duty switch: a
  /// responder who goes off duty mid-incident is still on the incident.
  onIncident('On Incident', 'Assigned and deployed to an active call');

  const ResponderAvailability(this.label, this.description);

  final String label;
  final String description;

  /// Order used when the table is sorted by availability (ascending):
  /// on an incident, then ready to dispatch, then off duty.
  int get sortRank => switch (this) {
        ResponderAvailability.onIncident => 0,
        ResponderAvailability.onDuty => 1,
        ResponderAvailability.offDuty => 2,
      };
}
