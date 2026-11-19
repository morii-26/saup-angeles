import '/enum/report_type.dart';

/// True for a report a dispatcher ingested from an SMS. Older SMS reports
/// were filed as preCallGuidance with source == 'sms', so both the stored
/// source and the report type are checked.
bool isSmsReportOrigin({required String source, required ReportType type}) =>
    source.trim().toLowerCase() == 'sms' || type == ReportType.sms;

/// True for a report the dispatcher typed in themselves (an SMS or a walk-in),
/// as opposed to one that arrived from the reporting app. Those never ring the
/// new-report sound: the dispatcher is the one filing them.
bool isDispatcherFiledOrigin({
  required String source,
  required ReportType type,
}) =>
    isSmsReportOrigin(source: source, type: type) ||
    type == ReportType.walkIn;
