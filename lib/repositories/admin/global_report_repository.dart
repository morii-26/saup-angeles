import '/models/admin/emergency_service_model.dart';
import '/models/report_model.dart';
import '/models/response_model.dart';

/// Access to reports across ALL departments (Super Admin only).
/// Dispatcher-facing repositories stay station-scoped.
abstract class GlobalReportRepository {
  /// Every report with all of its responses attached
  /// (ReportModel.withResponses). Emits once the reports, the responses and
  /// the station names have each loaded.
  Stream<List<ReportModel>> watchAllReports();

  /// Sends an unrouted [response] to [station] by hand: sets the response's
  /// `serviceID`, `serviceDistanceMeters` (when both locations are known) and
  /// `routingStatus`, and for a primary response also the report's own
  /// `serviceID` / `routingStatus`, in one batch.
  ///
  /// Throws [ArgumentError] when [station] is inactive or of another service
  /// type than the response.
  Future<void> rerouteResponse({
    required ReportModel report,
    required ResponseModel response,
    required EmergencyServiceModel station,
  });
}
