import 'package:cloud_firestore/cloud_firestore.dart';

import '/models/admin/admin_notification.dart';
import 'admin_notification_repository.dart';

class FirestoreAdminNotificationRepository
    implements AdminNotificationRepository {
  final FirebaseFirestore _firestore;

  FirestoreAdminNotificationRepository({FirebaseFirestore? firestore})
      : _firestore = firestore ?? FirebaseFirestore.instance;

  @override
  Stream<AdminNotification> watchArrivals() async* {
    // The newest few are enough: this only needs to see what gets added.
    final query = _firestore
        .collection('admin_notifications')
        .orderBy('createdAt', descending: true)
        .limit(20);

    var initial = true;

    await for (final snapshot in query.snapshots()) {
      // The first SERVER snapshot is everything that already existed. A
      // cached snapshot can come first and be empty; it is skipped too, so
      // the backlog is never mistaken for new arrivals.
      if (initial) {
        if (!snapshot.metadata.isFromCache) initial = false;
        continue;
      }

      for (final change in snapshot.docChanges) {
        if (change.type != DocumentChangeType.added) continue;

        final notification =
            AdminNotification.fromMap(change.doc.data(), change.doc.id);

        if (notification != null) yield notification;
      }
    }
  }

  @override
  Stream<List<AdminNotification>> watchUnverifiedAlerts({int limit = 100}) {
    return _watchByType(VerificationAlertType.unverifiedThreeDays, limit);
  }

  @override
  Stream<List<AdminNotification>> watchProfileEdits({int limit = 50}) {
    return _watchByType(VerificationAlertType.profileEdit, limit);
  }

  @override
  Stream<List<AdminNotification>> watchVerificationActivity({int limit = 100}) {
    return _watchByTypes(const [
      VerificationAlertType.newAccount,
      VerificationAlertType.resubmission,
      VerificationAlertType.staleDigest,
    ], limit);
  }

  Stream<List<AdminNotification>> _watchByType(
    VerificationAlertType type,
    int limit,
  ) {
    return _watchByTypes([type], limit);
  }

  // One filter on alertType and no orderBy, so no composite index is needed;
  // the newest-first sort happens here.
  Stream<List<AdminNotification>> _watchByTypes(
    List<VerificationAlertType> types,
    int limit,
  ) {
    final collection = _firestore.collection('admin_notifications');
    final query = types.length == 1
        ? collection.where('alertType', isEqualTo: types.single.code)
        : collection.where(
            'alertType',
            whereIn: [for (final t in types) t.code],
          );

    return query
        .limit(limit)
        .snapshots()
        .map((snapshot) {
      final alerts = [
        for (final doc in snapshot.docs)
          if (AdminNotification.fromMap(doc.data(), doc.id) case final a?) a,
      ]..sort((a, b) => (b.createdAt ?? DateTime(0))
          .compareTo(a.createdAt ?? DateTime(0)));

      return alerts;
    });
  }
}
