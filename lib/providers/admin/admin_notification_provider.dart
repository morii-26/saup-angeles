import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/models/admin/admin_notification.dart';
import '/models/admin/citizen_user_model.dart';
import '/repositories/admin/admin_notification_repository.dart';
import '/repositories/admin/firestore_admin_notification_repository.dart';
import '/providers/auth_provider.dart';
import '/services/admin/seen_alerts_store.dart';
import '/services/clock/app_clock.dart';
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

// ---------------------------------------------------------------------------
// Profile-edit alerts: a citizen changed their profile.
// ---------------------------------------------------------------------------

/// How long a profile-edit alert stays in the bell.
const kProfileEditAlertWindow = Duration(days: 7);

/// A profile-edit alert together with the account it is about, so the bell
/// can open that account's review dialog straight away.
class ProfileEditAlert {
  const ProfileEditAlert({required this.alert, required this.user});

  final AdminNotification alert;
  final CitizenUser user;
}

final _profileEditFeedProvider =
    StreamProvider.autoDispose<List<AdminNotification>>((ref) {
  return ref.watch(adminNotificationRepositoryProvider).watchProfileEdits();
});

/// Profile-edit alerts from the last [kProfileEditAlertWindow], newest first.
/// An alert for an account that no longer exists is dropped (there is nothing
/// left to open). Compared against real time: the alert's own time is the
/// server's, not the app clock's.
final profileEditAlertsProvider =
    Provider.autoDispose<List<ProfileEditAlert>>((ref) {
  final alerts =
      ref.watch(_profileEditFeedProvider).value ?? const <AdminNotification>[];
  final users = ref.watch(citizenUsersProvider).value ?? const <CitizenUser>[];
  final byId = {for (final u in users) u.uid: u};

  final cutoff = AppClock.realNow().subtract(kProfileEditAlertWindow);

  return [
    for (final alert in alerts)
      if (alert.createdAt case final at? when at.isAfter(cutoff))
        if (byId[alert.userId] case final user?)
          ProfileEditAlert(alert: alert, user: user),
  ];
});

/// The creation time (epoch ms) of the newest profile-edit alert this Super
/// Admin had already looked at in this browser; 0 when they never have.
/// Nothing is written to Firestore for "read": the collection is
/// write-protected, so the mark lives with the browser (see
/// seen_alerts_store.dart).
final profileEditsSeenAtProvider =
    NotifierProvider.autoDispose<ProfileEditsSeenNotifier, int>(
  ProfileEditsSeenNotifier.new,
);

class ProfileEditsSeenNotifier extends Notifier<int> {
  String? get _uid => ref.read(authProvider).admin?.uid;

  @override
  int build() {
    final uid = ref.watch(authProvider.select((s) => s.admin?.uid));

    return uid == null ? 0 : (readProfileEditsSeenAt(uid) ?? 0);
  }

  /// Marks everything currently listed as seen. Called when the bell closes,
  /// so the badge clears once the alerts have actually been on screen.
  void markAllSeen() {
    final uid = _uid;
    if (uid == null) return;

    var newest = state;
    for (final item in ref.read(profileEditAlertsProvider)) {
      final ms = item.alert.createdAt?.millisecondsSinceEpoch;
      if (ms != null && ms > newest) newest = ms;
    }

    if (newest == state) return;

    writeProfileEditsSeenAt(uid, newest);
    state = newest;
  }
}

/// Profile-edit alerts not seen yet: what the bell's badge adds on top of the
/// unverified-account count.
final unreadProfileEditCountProvider = Provider.autoDispose<int>((ref) {
  final seenAt = ref.watch(profileEditsSeenAtProvider);

  return ref.watch(profileEditAlertsProvider).where((item) {
    final ms = item.alert.createdAt?.millisecondsSinceEpoch;

    return ms != null && ms > seenAt;
  }).length;
});
