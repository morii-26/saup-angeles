import '/models/report_model.dart';
import '/models/reporters_model.dart';

/// Raw report data only — search/status/priority/date filters live in
/// ReportFilterState (report_filter_state.dart) instead, since this state
/// is shared by both tabs (see reportProvider) while filters must be
/// per-tab.
class ReportState {
  final List<ReportModel> reports;
  final Map<String, ReportersModel> reporters;
  final bool isLoading;
  final String? errorMessage;

  const ReportState({
    this.reports = const [],
    this.reporters = const {},
    this.isLoading = false,
    this.errorMessage,
  });

  ReportState copyWith({
    List<ReportModel>? reports,
    Map<String, ReportersModel>? reporters,
    bool? isLoading,
    String? errorMessage,
  }) {
    return ReportState(
      reports: reports ?? this.reports,
      reporters: reporters ?? this.reporters,
      isLoading: isLoading ?? this.isLoading,
      errorMessage: errorMessage,
    );
  }
}