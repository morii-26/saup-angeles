import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/enum/emergency_type.dart';
import '/enum/report_status.dart';
import '/models/report_model.dart';
import '/repositories/admin/firestore_global_report_repository.dart';
import '/repositories/admin/global_report_repository.dart';
import '/state/admin/global_reports_state.dart';
import '/state/report_export_state.dart';
import '/utils/report_filtering.dart';
import '/utils/report_sorting.dart';
import '/viewmodels/report_pagination_viewmodel.dart' show ReportPage;
import '/viewmodels/admin/global_reports_export_viewmodel.dart';
import '/viewmodels/admin/global_reports_viewmodel.dart';
import 'user_verification_provider.dart';

final globalReportRepositoryProvider = Provider<GlobalReportRepository>((ref) {
  return FirestoreGlobalReportRepository();
});

/// Every report from every department, live. The single source for the
/// Super Admin reports table and (Task 5) the global map.
///
/// A report that the routing function folded into an earlier one from the same
/// reporter ([ReportModel.isMerged]) is left out: it has no response, so it
/// would sit as "pending" forever, inflating the counts and doubling the map
/// pin. Its details are on the target report, under its follow-ups.
final globalReportsProvider = StreamProvider<List<ReportModel>>((ref) {
  return ref
      .watch(globalReportRepositoryProvider)
      .watchAllReports()
      .map((reports) => [for (final r in reports) if (!r.isMerged) r]);
});

final globalReportsViewModelProvider =
    NotifierProvider<GlobalReportsViewModel, GlobalReportsState>(
  GlobalReportsViewModel.new,
);

/// Which reports are ticked for Bulk Export, and whether an export is
/// running. Selection survives page and filter changes on purpose.
final globalReportsExportProvider =
    NotifierProvider<GlobalReportsExportViewModel, ReportExportState>(
  GlobalReportsExportViewModel.new,
);

/// userID -> full name, from the same `users` stream the verification panel
/// uses (no second read of the collection).
final reporterNamesProvider = Provider<Map<String, String>>((ref) {
  final users = ref.watch(citizenUsersProvider).value ?? const [];

  return {for (final u in users) u.uid: u.fullName};
});

/// Reports that have at least one unrouted response (no active station of that
/// service type existed). A Super Admin re-routes them by hand.
final unroutedReportsProvider = Provider<List<ReportModel>>((ref) {
  final all = ref.watch(globalReportsProvider).value ?? const <ReportModel>[];

  return all.where((r) => r.unroutedResponses.isNotEmpty).toList();
});

/// One report by ID from the raw, unfiltered global stream, so an open
/// detail dialog doesn't vanish when the table filters change.
final globalReportByIdProvider =
    Provider.family<ReportModel?, String>((ref, reportId) {
  final all = ref.watch(globalReportsProvider).value ?? const <ReportModel>[];

  for (final r in all) {
    if (r.reportID == reportId) return r;
  }

  return null;
});

/// Reports matching the active filters, newest first.
final filteredGlobalReportsProvider = Provider<List<ReportModel>>((ref) {
  final all = ref.watch(globalReportsProvider).value ?? const <ReportModel>[];
  final s = ref.watch(globalReportsViewModelProvider);
  final names = ref.watch(reporterNamesProvider);

  Iterable<ReportModel> results = all;

  if (s.department != null) {
    results = results.where((r) => r.emergencyType == s.department);
  }

  // Status, priority and date range reuse the dispatcher-side rules.
  results = applyReportFilters(results, s.toReportFilter());

  final q = s.query.trim().toLowerCase();

  if (q.isNotEmpty) {
    results = results.where((r) {
      return r.referenceNumber.toLowerCase().contains(q) ||
          r.description.toLowerCase().contains(q) ||
          r.assignedResponderName.toLowerCase().contains(q) ||
          r.assignedPartnerName.toLowerCase().contains(q) ||
          r.assignedAgencyName.toLowerCase().contains(q) ||
          (r.lockedReporterName ?? names[r.userID] ?? '')
              .toLowerCase()
              .contains(q);
    });
  }

  return sortByPriorityThenNewest(results);
});

class GlobalReportCounts {
  final int total;
  final int police;
  final int fire;
  final int medical;
  final int active;
  final int resolved;
  final int pending;

  const GlobalReportCounts({
    required this.total,
    required this.police,
    required this.fire,
    required this.medical,
    required this.active,
    required this.resolved,
    required this.pending,
  });
}

/// Summary-card numbers; they follow the active filters like the
/// dispatcher Reports tab does.
final globalReportCountsProvider = Provider<GlobalReportCounts>((ref) {
  final r = ref.watch(filteredGlobalReportsProvider);

  int ofType(EmergencyType t) => r.where((x) => x.emergencyType == t).length;

  return GlobalReportCounts(
    total: r.length,
    police: ofType(EmergencyType.police),
    fire: ofType(EmergencyType.fire),
    medical: ofType(EmergencyType.medical),
    active: r.where((x) => x.status != ReportStatus.resolved).length,
    resolved: r.where((x) => x.status == ReportStatus.resolved).length,
    pending: r.where((x) => x.status == ReportStatus.pending).length,
  );
});

/// Same [ReportPage] shape the dispatcher tables use, so one table widget
/// serves both dashboards.
final globalReportsPageProvider = Provider<ReportPage>((ref) {
  final all = ref.watch(filteredGlobalReportsProvider);
  final s = ref.watch(globalReportsViewModelProvider);

  final totalPages = max(1, (all.length / s.pageSize).ceil());

  // The live stream can shrink the list while the admin is on the last page.
  final page = s.page.clamp(0, totalPages - 1);
  final start = page * s.pageSize;
  final end = min(start + s.pageSize, all.length);

  return ReportPage(
    items: all.sublist(start, end),
    currentPage: page,
    totalPages: totalPages,
    totalItems: all.length,
    startIndex: all.isEmpty ? 0 : start + 1,
    endIndex: end,
  );
});
