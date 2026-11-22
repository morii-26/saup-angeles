import '/models/report_model.dart';
import '/models/reporters_model.dart';

/// Raw report data only — search/status/priority/date filters live in
/// ReportFilterState (report_filter_state.dart) instead, since this state
/// is shared by both tabs (see reportProvider) while filters must be
/// per-tab.
class ReportState {
  /// What the dispatcher tables show.
  final List<ReportModel> reports;

  /// Reports held back because their sender's reporting is suspended or
  /// banned for prank reports. They keep their status; the Super Admin sees
  /// them under Prank Appeals and they return when the restriction ends.
  final List<ReportModel> heldReports;
  final Map<String, ReportersModel> reporters;
  final bool isLoading;
  final String? errorMessage;

  /// True once the station's reports have been delivered at least once, even
  /// when that delivery was empty. Unlike [isLoading] it is never true for the
  /// untouched initial state and stays true across re-subscriptions, so a view
  /// can tell "no incidents" apart from "nothing has arrived yet" (the map's
  /// initial focus waits on it).
  final bool hasLoaded;

  const ReportState({
    this.reports = const [],
    this.heldReports = const [],
    this.reporters = const {},
    this.isLoading = false,
    this.errorMessage,
    this.hasLoaded = false,
  });

  ReportState copyWith({
    List<ReportModel>? reports,
    List<ReportModel>? heldReports,
    Map<String, ReportersModel>? reporters,
    bool? isLoading,
    String? errorMessage,
    bool? hasLoaded,
  }) {
    return ReportState(
      reports: reports ?? this.reports,
      heldReports: heldReports ?? this.heldReports,
      reporters: reporters ?? this.reporters,
      isLoading: isLoading ?? this.isLoading,
      errorMessage: errorMessage,
      hasLoaded: hasLoaded ?? this.hasLoaded,
    );
  }
}