enum ReportStatus {
  pending,
  accepted,
  dispatched,
  onScene,
  held,
  resolved,
  cancelled,
}

extension ReportStatusX on ReportStatus {
  /// resolved or cancelled: no more work on this report/response.
  bool get isClosed =>
      this == ReportStatus.resolved || this == ReportStatus.cancelled;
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
