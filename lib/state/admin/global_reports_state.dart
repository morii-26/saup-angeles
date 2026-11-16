import '/enum/emergency_type.dart';
import '/enum/police_concern_type.dart';
import '/enum/fire_type.dart';
import '/enum/police_emergency_filter.dart';
import '/enum/report_priority.dart';
import '/enum/report_status.dart';
import '/state/report_filter_state.dart';

const Object _noChange = Object();

/// Filters + paging for the Super Admin's all-departments reports table.
class GlobalReportsState {
  final String query;
  final EmergencyType? department;
  final ReportStatus? status;
  final ReportPriorityEnum? priority;
  final DateTime? start;
  final DateTime? end;

  /// Police only (department == police). The view only shows these controls
  /// for Police, and the ViewModel resets them whenever the department
  /// changes, so a hidden filter can never keep narrowing the table.
  final PoliceEmergencyFilter emergencyFilter;
  final PoliceConcernTypeEnum? policeConcernType;

  /// Fire only (department == fire); reset whenever the department changes.
  final FireTypeEnum? fireType;

  final int page; // zero-based
  final int pageSize;

  const GlobalReportsState({
    this.query = '',
    this.department,
    this.status,
    this.priority,
    this.start,
    this.end,
    this.emergencyFilter = PoliceEmergencyFilter.all,
    this.policeConcernType,
    this.fireType,
    this.page = 0,
    this.pageSize = 10,
  });

  bool get hasActiveFilters =>
      query.trim().isNotEmpty ||
      department != null ||
      status != null ||
      priority != null ||
      (start != null && end != null) ||
      emergencyFilter != PoliceEmergencyFilter.all ||
      policeConcernType != null ||
      fireType != null;

  /// The shared filter shape, so the existing applyReportFilters() rules
  /// (status / priority / police emergency + concern type / inclusive date
  /// range) are reused as-is. Text search is handled separately because it
  /// also matches reporter names.
  ReportFilterState toReportFilter() => ReportFilterState(
        selectedStatus: status,
        selectedPriority: priority,
        filterStartDate: start,
        filterEndDate: end,
        emergencyFilter: emergencyFilter,
        policeConcernType: policeConcernType,
        fireType: fireType,
      );

  GlobalReportsState copyWith({
    String? query,
    Object? department = _noChange,
    Object? status = _noChange,
    Object? priority = _noChange,
    Object? start = _noChange,
    Object? end = _noChange,
    PoliceEmergencyFilter? emergencyFilter,
    Object? policeConcernType = _noChange,
    Object? fireType = _noChange,
    int? page,
  }) {
    return GlobalReportsState(
      query: query ?? this.query,
      department: identical(department, _noChange)
          ? this.department
          : department as EmergencyType?,
      status:
          identical(status, _noChange) ? this.status : status as ReportStatus?,
      priority: identical(priority, _noChange)
          ? this.priority
          : priority as ReportPriorityEnum?,
      start: identical(start, _noChange) ? this.start : start as DateTime?,
      end: identical(end, _noChange) ? this.end : end as DateTime?,
      emergencyFilter: emergencyFilter ?? this.emergencyFilter,
      policeConcernType: identical(policeConcernType, _noChange)
          ? this.policeConcernType
          : policeConcernType as PoliceConcernTypeEnum?,
      fireType: identical(fireType, _noChange)
          ? this.fireType
          : fireType as FireTypeEnum?,
      page: page ?? this.page,
      pageSize: pageSize,
    );
  }
}
