import '/models/dispatched_report_entry.dart';

abstract class ResponderHistoryRepository {
  /// Every incident this station has sent [responderId] to, newest first.
  ///
  /// [isPartner] looks the responder up as the paired partner officer
  /// (`assignedPartnerID`) instead of the primary responder (`assignedTo`).
  ///
  /// Date filtering is NOT done here: the dialog filters the loaded list, so
  /// changing the range never costs another read.
  Future<List<DispatchedReportEntry>> fetchDispatchedReports({
    required String responderId,
    bool isPartner = false,
  });
}
