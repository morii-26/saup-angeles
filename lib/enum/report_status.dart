enum ReportStatus {
  pending,
  accepted,
  dispatched,
  onScene,

  /// Parked: the responder was pulled onto a higher-priority report (or the
  /// dispatcher paused the case). The assignee stays on the response and the
  /// stage it was in is kept in `statusBeforeHold`, so Resume restores it.
  /// The mobile app shows these as "On Hold".
  held,
  resolved,
}

/// Reads a stored status. Unknown or missing values fall back to
/// [ReportStatus.pending]. Used for both `reports.status` (derived by a Cloud
/// Function) and `responses.status`.
ReportStatus parseReportStatus(String? value) {
  for (final status in ReportStatus.values) {
    if (status.name == value) return status;
  }
  return ReportStatus.pending;
}
