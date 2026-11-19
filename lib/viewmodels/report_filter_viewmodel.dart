import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/enum/report_status.dart';
import '/enum/report_priority.dart';
import '/enum/report_type.dart';
import '/enum/police_concern_type.dart';
import '/enum/fire_type.dart';
import '/enum/police_emergency_filter.dart';
import '/state/report_filter_state.dart';

/// Same pattern as ReportPaginationViewModel in report_pagination_viewmodel.dart:
/// one class, instantiated once per tab via the two providers below, so
/// setting a filter on one tab can never bleed into the other's filter bar.
class ReportFilterViewModel extends Notifier<ReportFilterState> {
  @override
  ReportFilterState build() => const ReportFilterState();

  void search(String query) {
    state = state.copyWith(searchQuery: query);
  }

  void filterByStatus(ReportStatus? status) {
    state = state.copyWith(selectedStatus: status);
  }

  void filterByPriority(ReportPriorityEnum? priority) {
    state = state.copyWith(selectedPriority: priority);
  }

  /// Pass null for "All Report Types".
  void filterByReportType(ReportType? type) {
    state = state.copyWith(reportType: type);
  }

  /// Pass both as null to clear the date filter.
  void filterByDateRange(DateTime? start, DateTime? end) {
    state = state.copyWith(filterStartDate: start, filterEndDate: end);
  }

  /// Police only. Leaving Non-Emergency also drops the concern type, since
  /// that dropdown is only offered (and only meaningful) under
  /// Non-Emergency — otherwise a hidden filter would keep silently
  /// narrowing the list.
  void filterByEmergency(PoliceEmergencyFilter filter) {
    state = state.copyWith(
      emergencyFilter: filter,
      policeConcernType: filter == PoliceEmergencyFilter.nonEmergency
          ? state.policeConcernType
          : null,
    );
  }

  /// Police only. Pass null for "All Concern Types".
  void filterByPoliceConcernType(PoliceConcernTypeEnum? type) {
    state = state.copyWith(policeConcernType: type);
  }

  /// Fire only. Pass null for "All Fire Types".
  void filterByFireType(FireTypeEnum? type) {
    state = state.copyWith(fireType: type);
  }

  void clearFilters() {
    state = const ReportFilterState();
  }
}

/// Filter state for the Live Incidents tab: status, priority, and date
/// range. It has no search box, so searchQuery just stays at its default.
/// The shape is shared with Reports so applyReportFilters()
/// (report_filtering.dart) doesn't need two variants.
final liveIncidentsFilterProvider =
    NotifierProvider<ReportFilterViewModel, ReportFilterState>(
  ReportFilterViewModel.new,
);

/// Filter state for the Reports tab: search, status, priority, and date
/// range.
final reportsFilterProvider =
    NotifierProvider<ReportFilterViewModel, ReportFilterState>(
  ReportFilterViewModel.new,
);