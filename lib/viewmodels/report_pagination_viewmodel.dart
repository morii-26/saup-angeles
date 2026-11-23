import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/enum/report_status.dart';
import '/models/report_model.dart';
import '/state/report_pagination_state.dart';
import '/utils/report_filtering.dart';
import '/utils/report_sorting.dart';
import '/viewmodels/report_filter_viewmodel.dart';
import '/viewmodels/reports_viewmodel.dart';

// ─── Source lists ──────────────────────────────────────────────────────────

/// Statuses that count as "live" on the Live Incidents tab — also the exact
/// set offered by its Status filter dropdown (live_incidents_view.dart),
/// so the dropdown can never offer a status this tab wouldn't show anyway.
const liveReportStatuses = {
  ReportStatus.pending,
  ReportStatus.accepted,
  ReportStatus.dispatched,
  ReportStatus.onScene,
  ReportStatus.held,
};

/// Every report matching the Reports tab's active filters (search, status,
/// priority, date range — see reportsFilterProvider), ordered by priority
/// (Critical to Low) and newest first within a priority, the same rule as
/// Live Incidents.
final allReportsProvider = Provider<List<ReportModel>>((ref) {
  final reports = ref.watch(reportProvider.select((s) => s.reports));
  final filter = ref.watch(reportsFilterProvider);

  return sortByPriorityThenNewest(applyReportFilters(reports, filter));
});

/// The ONE list every Live Incidents surface starts from: the station's
/// reports that are still live (pending / accepted / dispatched / onScene /
/// held) and NOT flagged as a prank.
///
/// A prank-flagged report is not an incident to dispatch to, so it is left
/// out here, once, instead of in each consumer. The Live Incidents table, its
/// map pins and accuracy circles, the Full Map, the dashboard map, the
/// initial-focus target and the proximity badges all derive from this list,
/// so they can never disagree about whether a report is on screen.
///
/// Un-flagging a report puts it straight back (if its status is still live).
/// The raw `reportProvider` state is untouched: the Reports tab, the detail
/// dialog and the prank appeal flow still see the flagged report.
final liveIncidentReportsProvider = Provider<List<ReportModel>>((ref) {
  final reports = ref.watch(reportProvider.select((s) => s.reports));

  return [
    for (final r in reports)
      if (liveReportStatuses.contains(r.status) && !r.isPrank) r,
  ];
});

/// [liveIncidentReportsProvider], further narrowed by the Live Incidents
/// tab's own filters (see liveIncidentsFilterProvider), ordered by priority
/// (Critical to Low) and newest first within a priority. Used by both the
/// table and the map, so filtering incidents also filters the map pins.
///
/// Sorted here rather than in the repository on purpose: this provider
/// recomputes on every report-stream update, so a report arriving (or having
/// its priority changed) falls into its place at once, and a newer Low report
/// can never jump above an older Critical one.
final activeReportsProvider = Provider<List<ReportModel>>((ref) {
  final live = ref.watch(liveIncidentReportsProvider);
  final filter = ref.watch(liveIncidentsFilterProvider);

  return sortByPriorityThenNewest(applyReportFilters(live, filter));
});

// ─── ViewModel ─────────────────────────────────────────────────────────────

/// One instance per tab, so paging through Reports doesn't move the page on
/// Live Incidents (and vice versa). [_source] is the list being paged.
class ReportPaginationViewModel extends Notifier<ReportPaginationState> {
  final Provider<List<ReportModel>> _source;

  ReportPaginationViewModel(this._source);

  @override
  ReportPaginationState build() => const ReportPaginationState();

  int get _totalPages {
    final total = ref.read(_source).length;
    return max(1, (total / state.pageSize).ceil());
  }

  void next() {
    if (state.currentPage < _totalPages - 1) {
      state = state.copyWith(currentPage: state.currentPage + 1);
    }
  }

  void previous() {
    if (state.currentPage > 0) {
      state = state.copyWith(currentPage: state.currentPage - 1);
    }
  }

  /// Jumps back to the first page. Called from the View whenever a filter
  /// changes, so a new search/status/priority/date filter never leaves the
  /// dispatcher stranded on a now out-of-range page.
  void firstPage() {
    if (state.currentPage != 0) {
      state = state.copyWith(currentPage: 0);
    }
  }
}

/// Page state for Live Incidents.
final reportPaginationProvider =
    NotifierProvider<ReportPaginationViewModel, ReportPaginationState>(
  () => ReportPaginationViewModel(activeReportsProvider),
);

/// Page state for the Reports tab.
final allReportsPaginationProvider =
    NotifierProvider<ReportPaginationViewModel, ReportPaginationState>(
  () => ReportPaginationViewModel(allReportsProvider),
);

// ─── Derived: the current page ─────────────────────────────────────────────

class ReportPage {
  final List<ReportModel> items;
  final int currentPage; // zero-based
  final int totalPages;
  final int totalItems;
  final int startIndex; // 1-based, 0 when empty
  final int endIndex;

  const ReportPage({
    required this.items,
    required this.currentPage,
    required this.totalPages,
    required this.totalItems,
    required this.startIndex,
    required this.endIndex,
  });

  bool get hasPrevious => currentPage > 0;
  bool get hasNext => currentPage < totalPages - 1;
}

ReportPage _buildPage(
  List<ReportModel> all,
  ReportPaginationState pagination,
) {
  final totalPages = max(1, (all.length / pagination.pageSize).ceil());

  // Clamp: the live stream can shrink the list (e.g. a report gets
  // resolved) while the dispatcher is on the last page.
  final page = pagination.currentPage.clamp(0, totalPages - 1);

  final start = page * pagination.pageSize;
  final end = min(start + pagination.pageSize, all.length);

  return ReportPage(
    items: all.sublist(start, end),
    currentPage: page,
    totalPages: totalPages,
    totalItems: all.length,
    startIndex: all.isEmpty ? 0 : start + 1,
    endIndex: end,
  );
}

/// Current page of live reports (Live Incidents tab).
final reportPageProvider = Provider<ReportPage>((ref) {
  return _buildPage(
    ref.watch(activeReportsProvider),
    ref.watch(reportPaginationProvider),
  );
});

/// Current page of all reports (Reports tab).
final allReportsPageProvider = Provider<ReportPage>((ref) {
  return _buildPage(
    ref.watch(allReportsProvider),
    ref.watch(allReportsPaginationProvider),
  );
});