import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/models/admin/admin_notification.dart';
import '/models/admin/citizen_user_model.dart';
import '/repositories/admin/admin_notification_repository.dart';
import '/repositories/admin/firestore_admin_notification_repository.dart';
import '/providers/auth_provider.dart';
import '/services/admin/admin_notification_state_store.dart';
import '/services/clock/app_clock.dart';
import 'user_verification_provider.dart';

final adminNotificationRepositoryProvider =
    Provider<AdminNotificationRepository>((ref) {
  return FirestoreAdminNotificationRepository();
});

/// An arrival older than this is not "new": it is something that was already
/// in Firestore and only re-entered the query window (for example when a newer
/// alert was deleted). Generous, so a skewed browser clock cannot silence real
/// arrivals.
const kAdminArrivalMaxAge = Duration(minutes: 15);

/// Each verification alert as it arrives. Watched only by the Super Admin
/// dashboard, which plays the chime and shows the banner for each one;
/// autoDispose, so the listener closes when that screen goes away (the
/// collection is readable by Super Admins only).
///
/// Only genuinely new alerts come through:
///  * the repository drops the initial load (the backlog);
///  * an ID is emitted once per subscription, so a repeated snapshot or a
///    rebuild cannot replay it;
///  * an alert whose own time is older than [kAdminArrivalMaxAge] is dropped.
final adminArrivalProvider = StreamProvider.autoDispose<AdminNotification>((
  ref,
) {
  final seen = <String>{};

  return ref.watch(adminNotificationRepositoryProvider).watchArrivals().where((
    alert,
  ) {
    if (!seen.add(alert.id)) return false;

    final at = alert.createdAt;
    if (at != null &&
        AppClock.realNow().difference(at) > kAdminArrivalMaxAge) {
      return false;
    }

    return true;
  });
});

// ---------------------------------------------------------------------------
// The bell's notification list.
// ---------------------------------------------------------------------------

final _unverifiedAlertFeedProvider =
    StreamProvider.autoDispose<List<AdminNotification>>((ref) {
  return ref.watch(adminNotificationRepositoryProvider).watchUnverifiedAlerts();
});

final _profileEditFeedProvider =
    StreamProvider.autoDispose<List<AdminNotification>>((ref) {
  return ref.watch(adminNotificationRepositoryProvider).watchProfileEdits();
});

final _verificationActivityFeedProvider =
    StreamProvider.autoDispose<List<AdminNotification>>((ref) {
  return ref
      .watch(adminNotificationRepositoryProvider)
      .watchVerificationActivity();
});

/// How long a new-account, resubmission or profile-edit alert stays in the
/// bell.
const kAdminNotificationWindow = Duration(days: 7);

/// How long the scheduled "accounts are waiting" digest stays: it goes stale
/// quickly, and the next digest replaces it.
const kAdminDigestWindow = Duration(days: 2);

/// A notification as the bell shows it: the alert, the citizen it is about
/// (null for the digest, or when the account no longer exists) and whether
/// this Super Admin has already read it.
class AdminBellItem {
  const AdminBellItem({
    required this.notification,
    required this.user,
    required this.isRead,
  });

  final AdminNotification notification;
  final CitizenUser? user;
  final bool isRead;

  String get id => notification.id;
}

/// What this Super Admin has read and cleared, on this browser.
///
/// Nothing is written to Firestore for either: admin_notifications is
/// write-protected, so the marks live in localStorage (see
/// admin_notification_state_store.dart).
@immutable
class AdminNotificationMarks {
  const AdminNotificationMarks({
    this.read = const <String>{},
    this.dismissed = const <String>{},
  });

  final Set<String> read;
  final Set<String> dismissed;

  AdminNotificationMarks copyWith({
    Set<String>? read,
    Set<String>? dismissed,
  }) {
    return AdminNotificationMarks(
      read: read ?? this.read,
      dismissed: dismissed ?? this.dismissed,
    );
  }
}

final adminNotificationMarksProvider = NotifierProvider.autoDispose<
    AdminNotificationMarksNotifier, AdminNotificationMarks>(
  AdminNotificationMarksNotifier.new,
);

class AdminNotificationMarksNotifier extends Notifier<AdminNotificationMarks> {
  /// Oldest marks are dropped past this, so the stored value stays small.
  static const _maxMarks = 400;

  String? get _uid => ref.read(authProvider).admin?.uid;

  @override
  AdminNotificationMarks build() {
    final uid = ref.watch(authProvider.select((s) => s.admin?.uid));
    if (uid == null) return const AdminNotificationMarks();

    return _decode(readAdminNotificationState(uid));
  }

  /// Marks one notification read: the bell calls this when it is clicked.
  void markRead(String id) {
    if (state.read.contains(id)) return;

    _save(state.copyWith(read: {...state.read, id}));
  }

  /// Marks every listed notification read ("Mark all as read").
  void markAllRead(Iterable<String> ids) {
    final next = {...state.read, ...ids};
    if (next.length == state.read.length) return;

    _save(state.copyWith(read: next));
  }

  /// Removes one notification from this Super Admin's bell.
  void dismiss(String id) {
    _save(state.copyWith(dismissed: {...state.dismissed, id}));
  }

  /// Removes every listed notification from this Super Admin's bell.
  void dismissAll(Iterable<String> ids) {
    _save(state.copyWith(dismissed: {...state.dismissed, ...ids}));
  }

  void _save(AdminNotificationMarks next) {
    final capped = AdminNotificationMarks(
      read: _cap(next.read),
      dismissed: _cap(next.dismissed),
    );
    state = capped;

    final uid = _uid;
    if (uid == null) return;

    writeAdminNotificationState(
      uid,
      jsonEncode({
        'read': capped.read.toList(),
        'dismissed': capped.dismissed.toList(),
      }),
    );
  }

  static Set<String> _cap(Set<String> ids) {
    if (ids.length <= _maxMarks) return ids;

    return ids.skip(ids.length - _maxMarks).toSet();
  }

  static AdminNotificationMarks _decode(String? raw) {
    if (raw == null || raw.isEmpty) return const AdminNotificationMarks();

    try {
      final data = jsonDecode(raw);
      if (data is! Map) return const AdminNotificationMarks();

      Set<String> ids(String key) {
        final list = data[key];

        return {
          if (list is List)
            for (final id in list)
              if (id is String) id,
        };
      }

      return AdminNotificationMarks(
        read: ids('read'),
        dismissed: ids('dismissed'),
      );
    } catch (_) {
      return const AdminNotificationMarks();
    }
  }
}

/// Everything the bell lists, newest first, with each one's read state.
///
///  * "Unverified for 3 days", new-account and resubmission alerts are work
///    to do, so they drop out by themselves once the account is approved,
///    rejected or deleted;
///  * profile edits stay for [kAdminNotificationWindow];
///  * the digest stays for [kAdminDigestWindow];
///  * anything this Super Admin cleared is left out.
///
/// Compared against real time: an alert's own time is the server's, not the
/// app clock's.
final adminBellItemsProvider =
    Provider.autoDispose<List<AdminBellItem>>((ref) {
  final alerts = <AdminNotification>[
    ...?ref.watch(_unverifiedAlertFeedProvider).value,
    ...?ref.watch(_profileEditFeedProvider).value,
    ...?ref.watch(_verificationActivityFeedProvider).value,
  ];
  final users = ref.watch(citizenUsersProvider).value ?? const <CitizenUser>[];
  final marks = ref.watch(adminNotificationMarksProvider);

  final byId = {for (final u in users) u.uid: u};
  final now = AppClock.realNow();

  bool within(DateTime? at, Duration window) =>
      at != null && at.isAfter(now.subtract(window));

  final items = <AdminBellItem>[];

  for (final alert in alerts) {
    if (marks.dismissed.contains(alert.id)) continue;

    final user = byId[alert.userId];
    final at = alert.createdAt;

    final visible = switch (alert.alertType) {
      VerificationAlertType.unverifiedThreeDays =>
        user != null && user.isPending,
      VerificationAlertType.newAccount ||
      VerificationAlertType.resubmission =>
        user != null && user.isPending && within(at, kAdminNotificationWindow),
      VerificationAlertType.profileEdit =>
        user != null && within(at, kAdminNotificationWindow),
      VerificationAlertType.staleDigest => within(at, kAdminDigestWindow),
    };

    if (!visible) continue;

    items.add(
      AdminBellItem(
        notification: alert,
        user: user,
        isRead: marks.read.contains(alert.id),
      ),
    );
  }

  items.sort(
    (a, b) => (b.notification.createdAt ?? DateTime(0))
        .compareTo(a.notification.createdAt ?? DateTime(0)),
  );

  return items;
});

/// The bell's badge: listed notifications not read yet.
final adminUnreadCountProvider = Provider.autoDispose<int>((ref) {
  return ref.watch(adminBellItemsProvider).where((i) => !i.isRead).length;
});
