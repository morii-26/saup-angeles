import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/models/admin/admin_notification.dart';
import '/models/admin/citizen_user_model.dart';
import '/repositories/admin/admin_notification_repository.dart';
import '/repositories/admin/firestore_admin_notification_repository.dart';
import 'user_verification_provider.dart';

final adminNotificationRepositoryProvider =
    Provider<AdminNotificationRepository>((ref) {
  return FirestoreAdminNotificationRepository();
});

/// Each verification alert as it arrives. Watched only by the Super Admin
/// dashboard; autoDispose, so the listener closes when that screen goes away
/// (the collection is readable by Super Admins only).
final adminArrivalProvider = StreamProvider.autoDispose<AdminNotification>((
  ref,
) {
  return ref.watch(adminNotificationRepositoryProvider).watchArrivals();
});

/// An unverified-account alert together with the account it is about, so the
/// bell can open that account's review dialog straight away.
class UnverifiedAccountAlert {
  const UnverifiedAccountAlert({required this.alert, required this.user});

  final AdminNotification alert;
  final CitizenUser user;
}

/// The "unverified for 3 days" alerts that still need action, longest-waiting
/// first. An alert drops out by itself once its account is approved or
/// rejected (or deleted), so the list only ever holds work that is left.
///
/// Nothing is written for "read": the collection is write-protected, and
/// "still pending" is the only state that matters here.
final unverifiedAccountAlertsProvider =
    Provider.autoDispose<List<UnverifiedAccountAlert>>((ref) {
  final alerts =
      ref.watch(_unverifiedAlertFeedProvider).value ?? const <AdminNotification>[];
  final users = ref.watch(citizenUsersProvider).value ?? const <CitizenUser>[];
  final byId = {for (final u in users) u.uid: u};

  final open = <UnverifiedAccountAlert>[
    for (final alert in alerts)
      if (byId[alert.userId] case final user?)
        if (user.isPending) UnverifiedAccountAlert(alert: alert, user: user),
  ]..sort((a, b) {
      final x = a.user.createdAt, y = b.user.createdAt;

      if (x == null && y == null) return 0;
      if (x == null) return 1;
      if (y == null) return -1;

      return x.compareTo(y);
    });

  return open;
});

final _unverifiedAlertFeedProvider =
    StreamProvider.autoDispose<List<AdminNotification>>((ref) {
  return ref.watch(adminNotificationRepositoryProvider).watchUnverifiedAlerts();
});
