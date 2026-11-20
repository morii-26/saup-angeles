import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/enum/report_status.dart';
import '/models/report_model.dart';
import '/models/responder_model.dart';
import '/providers/responder_assignment_repository_provider.dart';
import '/state/dashboard_stats.dart';
import '/utils/report_sorting.dart';
import '/providers/response_time_provider.dart';
import '/viewmodels/reports_viewmodel.dart';

/// How many incidents the dashboard home table shows.
const dashboardIncidentLimit = 5;

/// Live list of the department's ACTIVE responders (busy and free), used only
/// for the Dispatched / Available Units cards. Scoped by the repository's
/// department query, so it never includes another department's responders.
final departmentRespondersProvider =
    StreamProvider.autoDispose<List<ResponderModel>>((ref) {
  final repository = ref.watch(responderAssignmentRepositoryProvider);

  if (repository == null) {
    return Stream.value(const <ResponderModel>[]);
  }

  return repository.watchActiveResponders();
});

/// Stat card numbers. Reports are station-scoped by FirestoreReportRepository
/// (every response routed to the dispatcher's station, each report "as seen by"
/// that station), so status, dispatchedAt and resolvedAt below are the
/// station's own response, and responders by departmentRespondersProvider.
final dashboardStatsProvider = Provider.autoDispose<DashboardStats>((ref) {
  final reports = ref.watch(reportProvider.select((s) => s.reports));
  final reportsLoading = ref.watch(reportProvider.select((s) => s.isLoading));
  final responders = ref.watch(departmentRespondersProvider).value;

  // The Avg Response Time card shows the CURRENT period of the frame picked on
  // the Average Response Time card (today / this week / this month / year).
  final series = ref.watch(responseTimeSeriesProvider);
  final current = series.isEmpty ? null : series.last;

  return DashboardStats(
    activeReports:
        reports.where((r) => r.status != ReportStatus.resolved).length,
    dispatchedUnits: responders
        ?.where((r) => r.isActive && r.isOnIncident)
        .length,
    availableUnits: responders
        ?.where((r) => r.isDispatchable)
        .length,
    averageResponseTime: current?.average,
    responseTimeCount: current?.count ?? 0,
    reportsLoaded: !(reportsLoading && reports.isEmpty),
  );
});

/// The top [dashboardIncidentLimit] unresolved reports, in the same order as
/// the Live Incidents table: Critical, High, Medium, Low, and the newest
/// first within a priority (see sortByPriorityThenNewest). Independent of the
/// Live Incidents tab's filters, so filtering there never changes the
/// dashboard.
///
/// Sorted BEFORE the limit is applied, and recomputed on every report-stream
/// update: a newly reported Critical incident slots in above the High ones at
/// once (pushing the lowest-priority row off the list), and a newer Low report
/// can never sit above an older Critical one.
final latestActiveIncidentsProvider =
    Provider.autoDispose<List<ReportModel>>((ref) {
  final reports = ref.watch(reportProvider.select((s) => s.reports));

  final active = sortByPriorityThenNewest(
    reports.where((r) => r.status != ReportStatus.resolved),
  );

  return active.take(dashboardIncidentLimit).toList();
});
