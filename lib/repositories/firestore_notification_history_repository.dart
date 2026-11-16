import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';

import '/models/notification_alert_model.dart';
import '/repositories/notification_history_repository.dart';

/// Stores notifications at `dispatcher/{dispatcherId}/notifications/{alertId}`.
class FirestoreNotificationHistoryRepository
    implements NotificationHistoryRepository {
  FirestoreNotificationHistoryRepository({FirebaseFirestore? firestore})
      : _firestore = firestore ?? FirebaseFirestore.instance;

  final FirebaseFirestore _firestore;

  CollectionReference<Map<String, dynamic>> _collection(String dispatcherId) =>
      _firestore
          .collection('dispatcher')
          .doc(dispatcherId)
          .collection('notifications');

  @override
  Stream<List<NotificationAlertModel>> watchHistory(
    String dispatcherId, {
    int limit = 50,
  }) {
    return _collection(dispatcherId)
        .orderBy('occurredAt', descending: true)
        .limit(limit)
        .snapshots()
        .map((snapshot) {
      final alerts = <NotificationAlertModel>[];
      for (final doc in snapshot.docs) {
        // Legacy prank alerts, unknown types and malformed docs are skipped
        // here, so they never reach the log, the unread badge or the bell.
        final alert = NotificationAlertModel.tryFromMap(doc.data());
        if (alert == null) {
          debugPrint('Ignoring legacy/unreadable notification ${doc.id}');
          continue;
        }
        alerts.add(alert);
      }
      return alerts;
    });
  }

  @override
  Future<bool> addIfAbsent(
    String dispatcherId,
    NotificationAlertModel alert,
  ) {
    final ref = _collection(dispatcherId).doc(alert.id);
    return _firestore.runTransaction<bool>((tx) async {
      final existing = await tx.get(ref);
      if (existing.exists) return false;
      tx.set(ref, alert.toMap());
      return true;
    });
  }

  @override
  Future<void> deleteNotification(String dispatcherId, String alertId) {
    return _collection(dispatcherId).doc(alertId).delete();
  }

  @override
  Future<void> markRead(String dispatcherId, String alertId) async {
    try {
      await _collection(dispatcherId).doc(alertId).update({'isRead': true});
    } on FirebaseException catch (e) {
      // Removed in the meantime: nothing left to mark.
      if (e.code != 'not-found') rethrow;
    }
  }

  @override
  Future<void> markAllRead(String dispatcherId) async {
    // Batches are capped at 500 writes, so loop in case there is a backlog.
    while (true) {
      final unread = await _collection(dispatcherId)
          .where('isRead', isEqualTo: false)
          .limit(400)
          .get();
      if (unread.docs.isEmpty) return;

      final batch = _firestore.batch();
      for (final doc in unread.docs) {
        batch.update(doc.reference, {'isRead': true});
      }
      await batch.commit();

      if (unread.docs.length < 400) return;
    }
  }
}