import '/enum/report_type.dart';
import '/models/report_model.dart';

/// Builds the report `metadata` map for an audit entry. Mirrors
/// reportMetadata() in functions/audit.js, so a report action looks the same
/// whether the web app (client) or a Cloud Function (server) wrote it.
///
/// [extra] is merged last (responder info, previous priority, ...).
Map<String, dynamic> reportAuditMetadata(
  ReportModel report, {
  Map<String, dynamic> extra = const {},
}) {
  // 'sms' wins over the stored reportType: reports filed before the SMS type
  // existed are preCallGuidance reports with source == 'sms'.
  final reportType = (report.source == 'sms' || report.reportType == ReportType.sms)
      ? 'sms'
      : (report.reportType.name == 'normal'
          ? 'standard'
          : report.reportType.name);

  return {
    'referenceNumber': report.referenceNumber,
    'incidentType': report.emergencyType.name,
    'policeConcernType': report.policeConcernType?.name,
    'fireType': report.fireType?.name,
    'priority': report.priority.name,
    'reportType': reportType,
    'guidanceAnswerCount': report.guidanceAnswers.length,
    'attachmentCount': report.attachments.length,
    'victimCount': report.victims.length,
    'clientCreatedAt': report.createdAt.toUtc().toIso8601String(),
    ...extra,
  };
}
