/// The Emergency / Non-Emergency toggle shown to police dispatchers.
///
/// There is no stored emergency flag on a report: a police report is
/// non-emergency exactly when it carries a policeConcernType, and
/// emergency when that field is null (see applyReportFilters).
enum PoliceEmergencyFilter {
  all,
  emergency,
  nonEmergency;

  String get label {
    switch (this) {
      case PoliceEmergencyFilter.all:
        return 'All';
      case PoliceEmergencyFilter.emergency:
        return 'Emergency';
      case PoliceEmergencyFilter.nonEmergency:
        return 'Non-Emergency';
    }
  }
}