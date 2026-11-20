import '/models/admin/admin_notification.dart';

abstract class AdminNotificationRepository {
  /// Emits each notification that ARRIVES while the stream is being
  /// listened to. Notifications that already existed when listening began are
  /// not replayed: the pending count and the verification table show the
  /// backlog, this stream is only for "something just came in".
  Stream<AdminNotification> watchArrivals();

  /// The newest unverified-account alerts (`unverified_3_days`), live, newest
  /// first. Unlike [watchArrivals] this includes what already existed, so an
  /// alert written while no Super Admin was signed in is still waiting here.
  Stream<List<AdminNotification>> watchUnverifiedAlerts({int limit = 100});

  /// The newest profile-edit alerts (`profile_edit`), live, newest first.
  /// Includes what already existed, so an edit made while no Super Admin was
  /// signed in is still waiting in the bell.
  Stream<List<AdminNotification>> watchProfileEdits({int limit = 50});

  /// The newest alerts about accounts entering the verification queue
  /// (`new_account`, `resubmission`) and the scheduled `stale_digest`, live.
  /// Includes what already existed, so the bell keeps a history of them
  /// instead of only flashing them once as a banner.
  Stream<List<AdminNotification>> watchVerificationActivity({int limit = 100});
}
