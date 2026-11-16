import '/enum/emergency_type.dart';
import '/models/notification_alert_model.dart';
import '/models/report_model.dart';

/// A single thing that happened to a report at one station: its response was
/// created, a responder was dispatched, that responder arrived on scene, or
/// the response was resolved.
class ReportNotificationEvent {
  const ReportNotificationEvent({required this.type, required this.report});

  final NotificationEventType type;

  /// The incident as the station sees it (ReportModel.asSeenBy): status,
  /// responder and timestamps are the station's own response.
  final ReportModel report;
}

abstract class NotificationRepository {
  /// Emits one [ReportNotificationEvent] per lifecycle event (new, dispatched,
  /// onScene, resolved) on the responses routed to the station [serviceID]
  /// (the [department] is that station's service type), starting from the
  /// moment the stream is subscribed to. Events that already happened before
  /// subscribing are never replayed. Empty when [serviceID] is empty.
  Stream<ReportNotificationEvent> watchReportEvents(
    EmergencyType department,
    String serviceID,
  );
}
