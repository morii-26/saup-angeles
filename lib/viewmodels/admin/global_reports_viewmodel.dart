import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/enum/emergency_type.dart';
import '/enum/police_concern_type.dart';
import '/enum/fire_type.dart';
import '/enum/police_emergency_filter.dart';
import '/enum/report_priority.dart';
import '/enum/report_status.dart';
import '/providers/admin/global_report_provider.dart';
import '/state/admin/global_reports_state.dart';

class GlobalReportsViewModel extends Notifier<GlobalReportsState> {
  @override
  GlobalReportsState build() => const GlobalReportsState();

  // Every filter change returns to page 1 so a narrower result set never
  // leaves the admin stranded on an out-of-range page.

  void search(String query) => state = state.copyWith(query: query, page: 0);

  /// Choosing any department other than Police also clears the two police
  /// filters: their controls disappear, and a filter the admin can no longer
  /// see must not keep hiding rows.
  void filterByDepartment(EmergencyType? department) {
    final isPolice = department == EmergencyType.police;
    final isFire = department == EmergencyType.fire;

    state = state.copyWith(
      department: department,
      emergencyFilter: isPolice ? state.emergencyFilter : PoliceEmergencyFilter.all,
      policeConcernType: isPolice ? state.policeConcernType : null,
      fireType: isFire ? state.fireType : null,
      page: 0,
    );
  }

  /// Police only. Leaving Non-Emergency also drops the concern type, because
  /// that dropdown only exists under Non-Emergency.
  void filterByEmergency(PoliceEmergencyFilter filter) {
    state = state.copyWith(
      emergencyFilter: filter,
      policeConcernType: filter == PoliceEmergencyFilter.nonEmergency
          ? state.policeConcernType
          : null,
      page: 0,
    );
  }

  /// Police, Non-Emergency only. Pass null for "All Concern Types".
  void filterByPoliceConcernType(PoliceConcernTypeEnum? type) =>
      state = state.copyWith(policeConcernType: type, page: 0);

  /// Fire only. Pass null for "All Fire Types".
  void filterByFireType(FireTypeEnum? type) =>
      state = state.copyWith(fireType: type, page: 0);

  void filterByStatus(ReportStatus? status) =>
      state = state.copyWith(status: status, page: 0);

  void filterByPriority(ReportPriorityEnum? priority) =>
      state = state.copyWith(priority: priority, page: 0);

  /// Pass both as null to clear the date range.
  void filterByDateRange(DateTime? start, DateTime? end) =>
      state = state.copyWith(start: start, end: end, page: 0);

  void clearFilters() {
    state = const GlobalReportsState().copyWith(page: 0);
  }

  void next() {
    final total = ref.read(filteredGlobalReportsProvider).length;
    final pages = max(1, (total / state.pageSize).ceil());

    if (state.page < pages - 1) state = state.copyWith(page: state.page + 1);
  }

  void previous() {
    if (state.page > 0) state = state.copyWith(page: state.page - 1);
  }
}
