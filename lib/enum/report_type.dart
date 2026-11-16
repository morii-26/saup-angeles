enum ReportType {
  normal,
  preCallGuidance,
  quick,

  /// Filed by a dispatcher from a text message (Log SMS Report).
  sms,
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
      };
}

/// Reads a stored `reportType`, ignoring case, so 'SMS' and 'sms' both work.
/// Unknown or missing values fall back to [ReportType.normal].
ReportType parseReportType(String? value) {
  switch (value?.trim().toLowerCase()) {
    case 'sms':
      return ReportType.sms;
    case 'precallguidance':
      return ReportType.preCallGuidance;
    case 'quick':
      return ReportType.quick;
    default:
      return ReportType.normal;
  }
}
