import '/enum/report_status.dart';
import '/enum/report_priority.dart';
import '/enum/report_type.dart';
import '/enum/police_concern_type.dart';
import '/enum/fire_type.dart';
import '/enum/police_emergency_filter.dart';

const _noChange = Object();

/// One shape, two independent instances (see report_filter_viewmodel.dart) —
/// Live Incidents sets selectedStatus/selectedPriority/date range, Reports
/// additionally uses searchQuery. Unused fields on either instance just
/// stay at their defaults.
///
/// emergencyFilter / policeConcernType are only ever changed from the
/// police-only filter row, and fireType from the fire-only dropdown, so for
/// the other departments they stay at their defaults and have no effect.
class ReportFilterState {
  final String searchQuery;
  final ReportStatus? selectedStatus;
  final ReportPriorityEnum? selectedPriority;
  final ReportType? reportType;
  final DateTime? filterStartDate;
  final DateTime? filterEndDate;
  final PoliceEmergencyFilter emergencyFilter;
  final PoliceConcernTypeEnum? policeConcernType;
  final FireTypeEnum? fireType;

  const ReportFilterState({
    this.searchQuery = '',
    this.selectedStatus,
    this.selectedPriority,
    this.reportType,
    this.filterStartDate,
    this.filterEndDate,
    this.emergencyFilter = PoliceEmergencyFilter.all,
    this.policeConcernType,
    this.fireType,
  });

  ReportFilterState copyWith({
    String? searchQuery,
    Object? selectedStatus = _noChange,
    Object? selectedPriority = _noChange,
    Object? reportType = _noChange,
    Object? filterStartDate = _noChange,
    Object? filterEndDate = _noChange,
    PoliceEmergencyFilter? emergencyFilter,
    Object? policeConcernType = _noChange,
    Object? fireType = _noChange,
  }) {
    return ReportFilterState(
      searchQuery: searchQuery ?? this.searchQuery,
      selectedStatus: identical(selectedStatus, _noChange)
          ? this.selectedStatus
          : selectedStatus as ReportStatus?,
      selectedPriority: identical(selectedPriority, _noChange)
          ? this.selectedPriority
          : selectedPriority as ReportPriorityEnum?,
      reportType: identical(reportType, _noChange)
          ? this.reportType
          : reportType as ReportType?,
      filterStartDate: identical(filterStartDate, _noChange)
          ? this.filterStartDate
          : filterStartDate as DateTime?,
      filterEndDate: identical(filterEndDate, _noChange)
          ? this.filterEndDate
          : filterEndDate as DateTime?,
      emergencyFilter: emergencyFilter ?? this.emergencyFilter,
      policeConcernType: identical(policeConcernType, _noChange)
          ? this.policeConcernType
          : policeConcernType as PoliceConcernTypeEnum?,
      fireType: identical(fireType, _noChange)
          ? this.fireType
          : fireType as FireTypeEnum?,
    );
  }
}