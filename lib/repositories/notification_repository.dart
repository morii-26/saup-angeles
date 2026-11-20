import '/enum/emergency_type.dart';
import '/models/notification_alert_model.dart';
import '/models/report_model.dart';

/// Anything the station's live feed can emit: a notification-worthy event
/// ([ReportNotificationEvent]) or a silent "this report changed" signal
/// ([ReportUpdateActivity]) that only drives the update chime.
sealed class StationActivity {
  const StationActivity();
}

/// A single thing that happened to a report at one station: its response was
/// created, a responder was dispatched, that responder arrived on scene, the
/// response was resolved, or the responder added a note / uploaded a file.
final class ReportNotificationEvent extends StationActivity {
  const ReportNotificationEvent({
    required this.type,
    required this.report,
    this.detail = '',
    this.itemCount = 1,
    this.idKey = '',
    this.occurredAt,
  });

  final NotificationEventType type;

  /// The incident as the station sees it (ReportModel.asSeenBy): status,
  /// responder and timestamps are the station's own response.
  final ReportModel report;

  /// For note / attachment events: a short description of the newest item,
  /// how many items this event stands for, a key identifying that batch (so a
  /// replay is not logged twice) and when it was added.
  final String detail;
  final int itemCount;
  final String idKey;
  final DateTime? occurredAt;
}

/// A genuine change to a report that is still being worked (the `reports`
/// document, or the station's `responses` document) that has no notification
/// of its own. Rings the update chime and nothing else.
final class ReportUpdateActivity extends StationActivity {
  const ReportUpdateActivity({required this.reportID});

  final String reportID;
}

abstract class NotificationRepository {
  /// Emits [StationActivity] for the responses routed to the station
  /// [serviceID] (the [department] is that station's service type), starting
  /// from the moment the stream is subscribed to. Whatever already existed
  /// before subscribing is never replayed. Empty when [serviceID] is empty.
  ///
  /// Guarantees:
  ///  * the initial load of responses and reports emits nothing;
  ///  * nothing is emitted for a response once it is resolved (apart from the
  ///    resolved event itself), nor for the dispatcher's own pending writes;
  ///  * a snapshot that changes no field a dispatcher acts on emits nothing.
  Stream<StationActivity> watchStationActivity(
    EmergencyType department,
    String serviceID,
  );
}
