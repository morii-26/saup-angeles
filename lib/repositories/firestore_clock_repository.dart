import 'package:cloud_firestore/cloud_firestore.dart';

import '/services/clock/app_clock.dart';

/// The shared clock setting at `system/appClock`. Dispatchers and Super Admins
/// can read it; only a Super Admin can write it (see firestore.rules). The
/// scheduled Cloud Functions read the same document (functions/app_clock.js).
class FirestoreClockRepository {
  FirestoreClockRepository({FirebaseFirestore? firestore})
      : _doc = (firestore ?? FirebaseFirestore.instance)
            .collection('system')
            .doc('appClock');

  final DocumentReference<Map<String, dynamic>> _doc;

  /// Emits the current setting, then every change. A missing document is
  /// network time.
  Stream<ClockSettings> watch() =>
      _doc.snapshots().map((snap) => ClockSettings.fromMap(snap.data()));

  Future<void> save(ClockSettings settings, {required String updatedBy}) {
    return _doc.set({
      ...settings.toMap(),
      'updatedAt': FieldValue.serverTimestamp(),
      'updatedBy': updatedBy,
    });
  }
}
