import 'package:cloud_firestore/cloud_firestore.dart';
import '/services/clock/app_clock.dart';

import '/models/audit/audit_log_entry.dart';
import 'audit_log_repository.dart';

class FirestoreAuditLogRepository implements AuditLogRepository {
  final FirebaseFirestore _firestore;

  FirestoreAuditLogRepository({FirebaseFirestore? firestore})
      : _firestore = firestore ?? FirebaseFirestore.instance;

  @override
  Stream<List<AuditLogEntry>> watchRecent({
    int limit = 500,
    Duration within = const Duration(hours: 24),
  }) {
    // Only entries inside the window are read at all (saves reads). A range
    // filter plus orderBy on the same field needs no composite index.
    final since = Timestamp.fromDate(AppClock.realNow().subtract(within));

    return _firestore
        .collection('audit_logs')
        .where('createdAt', isGreaterThanOrEqualTo: since)
        .orderBy('createdAt', descending: true)
        .limit(limit)
        .snapshots()
        .map(
          (snapshot) => [
            for (final doc in snapshot.docs)
              AuditLogEntry.fromMap(doc.data(), doc.id),
          ],
        );
  }
}
