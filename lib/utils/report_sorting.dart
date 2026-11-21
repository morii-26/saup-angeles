import '/enum/report_priority.dart';
import '/models/report_model.dart';

/// Higher = more urgent. Spelled out (not `index`) so reordering the enum
/// can never silently flip the table.
int priorityRank(ReportPriorityEnum priority) {
  switch (priority) {
    case ReportPriorityEnum.critical:
      return 3;
    case ReportPriorityEnum.high:
      return 2;
    case ReportPriorityEnum.medium:
      return 1;
    case ReportPriorityEnum.low:
      return 0;
  }
}

/// Priority first (Critical, High, Medium, Low), then creation time (newest
/// first), then report id as the last tie-break so two reports created in the
/// same instant never swap places between rebuilds.
///
/// Exposed as a comparator so every table (Live Incidents, Reports and the
/// Super Admin Received Reports) shares exactly one ordering rule.
int compareByPriorityThenNewest(ReportModel a, ReportModel b) {
  final byPriority = priorityRank(b.priority).compareTo(priorityRank(a.priority));

  if (byPriority != 0) return byPriority;

  final byNewest = b.createdAt.compareTo(a.createdAt);

  if (byNewest != 0) return byNewest;

  return a.reportID.compareTo(b.reportID);
}

/// Table order: Critical, High, Medium, Low; within one priority the newest
/// report first.
///
/// A pure function of the list, so it is re-applied on every stream update
/// (see activeReportsProvider / allReportsProvider): a new report lands in its
/// priority's block at its chronological position, and a report whose priority
/// was changed moves to its new block.
List<ReportModel> sortByPriorityThenNewest(Iterable<ReportModel> reports) {
  return reports.toList()..sort(compareByPriorityThenNewest);
}
