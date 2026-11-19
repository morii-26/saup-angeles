import '/enum/police_emergency_filter.dart';
import '/models/report_model.dart';
import '/state/report_filter_state.dart';

/// Applies search, status, priority, report type, police emergency/concern-type, fire
/// type, and date-range filters — in that
/// order — to [reports]. The single source of truth for filtering rules;
/// both allReportsProvider (Reports tab) and activeReportsProvider (Live
/// Incidents tab) in report_pagination_viewmodel.dart call this against
/// their own ReportFilterState instance, so the two tabs can have
/// different active filters without duplicating this logic.
Iterable<ReportModel> applyReportFilters(
  Iterable<ReportModel> reports,
  ReportFilterState filter,
) {
  Iterable<ReportModel> results = reports;

  final query = filter.searchQuery.trim().toLowerCase();

  if (query.isNotEmpty) {
    results = results.where((report) {
      final referenceNumber = report.referenceNumber.toLowerCase();
      final description = report.description.toLowerCase();
      final assignedResponderName =
          report.assignedResponderName.toLowerCase();

      return referenceNumber.contains(query) ||
          description.contains(query) ||
          assignedResponderName.contains(query);
    });
  }

  final selectedStatus = filter.selectedStatus;

  if (selectedStatus != null) {
    results = results.where((report) => report.status == selectedStatus);
  }

  final selectedPriority = filter.selectedPriority;

  if (selectedPriority != null) {
    results = results.where((report) => report.priority == selectedPriority);
  }

  final reportType = filter.reportType;

  if (reportType != null) {
    results = results.where((report) => report.reportType == reportType);
  }

  // Police only. A police report is non-emergency exactly when it carries a
  // policeConcernType; emergency reports have none.
  switch (filter.emergencyFilter) {
    case PoliceEmergencyFilter.all:
      break;
    case PoliceEmergencyFilter.emergency:
      results = results.where((report) => report.policeConcernType == null);
    case PoliceEmergencyFilter.nonEmergency:
      results = results.where((report) => report.policeConcernType != null);
  }

  final concernType = filter.policeConcernType;

  if (concernType != null) {
    results = results.where((report) => report.policeConcernType == concernType);
  }

  // Fire only. Reports without a fireType (older fire reports, or other
  // departments) are hidden while a specific fire type is selected.
  final fireType = filter.fireType;

  if (fireType != null) {
    results = results.where((report) => report.fireType == fireType);
  }

  final start = filter.filterStartDate;
  final end = filter.filterEndDate;

  if (start != null && end != null) {
    // createdAt carries a time-of-day component but the date-range picker
    // only selects calendar days, so widen to the full start/end days.
    final startOfDay = DateTime(start.year, start.month, start.day);
    final endOfDay = DateTime(end.year, end.month, end.day, 23, 59, 59, 999);

    results = results.where(
      (report) =>
          !report.createdAt.isBefore(startOfDay) &&
          !report.createdAt.isAfter(endOfDay),
    );
  }

  return results;
}