enum ReportStatus {
  pending,
  accepted,
  dispatched,
  onScene,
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
