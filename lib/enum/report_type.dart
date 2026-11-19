enum ReportType {
  normal,
  preCallGuidance,
  quick,

  /// Filed by a dispatcher from a text message (Log SMS Report).
  sms,

  /// Filed by a dispatcher for a person who reported in person at the
  /// station, outside the app (Log Walk-in Report). Stored as `walkIn`.
  walkIn,
}

extension ReportTypeX on ReportType {
  /// What is stored in Firestore `reportType`: the enum name, so SMS reports
  /// are written as lower-case `sms` (like `quick`, `normal`, ...), matching
  /// the mobile app. Older documents may still hold 'SMS'; parseReportType
  /// reads both.
  String get wireValue => name;

  /// Shared label for the Report Type column, detail dialog and PDF.
  String get label => switch (this) {
        ReportType.normal => 'Normal',
        ReportType.preCallGuidance => 'Pre-call guidance',
        ReportType.quick => 'Quick',
        ReportType.sms => 'SMS',
        ReportType.walkIn => 'Walk-in',
      };
}

/// Reads a stored `reportType`, ignoring case, so 'SMS' and 'sms' both work.
/// Unknown or missing values fall back to [ReportType.normal].
ReportType parseReportType(String? value) {
  switch (value?.trim().toLowerCase()) {
    case 'sms':
      return ReportType.sms;
    case 'walkin':
      return ReportType.walkIn;
    case 'precallguidance':
      return ReportType.preCallGuidance;
    case 'quick':
      return ReportType.quick;
    default:
      return ReportType.normal;
  }
}
