import '/models/notification_alert_model.dart';

/// Persistent, per-dispatcher log of notifications. Kept separate from
/// [NotificationRepository], which only streams live report lifecycle events.
abstract class NotificationHistoryRepository {
  /// Live view of the dispatcher's most recent notifications, newest first.
  Stream<List<NotificationAlertModel>> watchHistory(
    String dispatcherId, {
    int limit = 50,
  });

  /// Writes [alert] only if no entry with the same ID exists yet.
  /// Returns `true` if it was newly created, `false` if it already existed
  /// (e.g. a replayed event after logging back in).
  Future<bool> addIfAbsent(String dispatcherId, NotificationAlertModel alert);

  /// Marks every unread notification for this dispatcher as read.
  Future<void> markAllRead(String dispatcherId);

  /// Marks one notification as read. Marking an entry that no longer exists
  /// (e.g. removed meanwhile) is not an error.
  Future<void> markRead(String dispatcherId, String alertId);

  /// Permanently deletes one notification from this dispatcher's log.
  /// Deleting an entry that no longer exists is not an error.
  Future<void> deleteNotification(String dispatcherId, String alertId);
}