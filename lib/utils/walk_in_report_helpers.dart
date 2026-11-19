import '/enum/emergency_type.dart';
import '/enum/report_priority.dart';

/// Reporter name filed when the person at the counter would not give one.
/// Stored as the report's `reporterName`, so it reads the same in the table,
/// the detail dialog and the PDF.
const anonymousWalkInName = 'Anonymous walk-in';

/// Shortest "what happened" the form accepts: enough to be useful to the
/// responder, short enough not to slow down a report at the counter.
const walkInMinDescriptionLength = 10;

/// Starting priority for a walk-in report. A police report that is only a
/// non-emergency (noise, a lost item, ...) starts Low; everything else starts
/// High. The dispatcher can change it on the form, and afterwards from Live
/// Incidents.
ReportPriorityEnum walkInDefaultPriority({required bool nonEmergency}) =>
    nonEmergency ? ReportPriorityEnum.low : ReportPriorityEnum.high;

/// The services a dispatcher may also alert besides their own: the other two,
/// in a stable order. Written to `reports.secondaryServices`; the
/// onReportCreated Cloud Function then creates one
/// `responses/{reportID}_{service}` per entry.
List<EmergencyType> walkInAlertOptions(EmergencyType primary) => [
      for (final service in EmergencyType.values)
        if (service != primary) service,
    ];

/// What the dispatcher typed for the reporter's name, or the anonymous label.
String walkInReporterName(String typed, {required bool declined}) =>
    declined ? anonymousWalkInName : typed.trim();

String? walkInNameError(String raw) => raw.trim().length < 2
    ? 'Enter the reporter\'s name, or tick "Reporter declined to give '
        'details".'
    : null;

/// Blank is fine (many walk-ins give no number). Something typed must look
/// like a number.
String? walkInContactError(String raw) {
  if (raw.trim().isEmpty) return null;

  return raw.replaceAll(RegExp(r'\D'), '').length < 7
      ? 'Enter a valid contact number, or leave it blank.'
      : null;
}

String? walkInDescriptionError(String raw) =>
    raw.trim().length < walkInMinDescriptionLength
        ? 'Describe what happened (at least $walkInMinDescriptionLength '
            'characters).'
        : null;
