import 'package:cloud_firestore/cloud_firestore.dart';

import '/models/admin/emergency_service_model.dart';
import 'emergency_service_repository.dart';

class FirestoreEmergencyServiceRepository
    implements EmergencyServiceRepository {
  final FirebaseFirestore _firestore;

  FirestoreEmergencyServiceRepository({FirebaseFirestore? firestore})
      : _firestore = firestore ?? FirebaseFirestore.instance;

  CollectionReference<Map<String, dynamic>> get _col =>
      _firestore.collection('emergencyServices');

  @override
  Stream<List<EmergencyServiceModel>> watchAll() {
    return _col.snapshots().map((snapshot) {
      final services = snapshot.docs
          .map((doc) => EmergencyServiceModel.tryFromMap(doc.data(), doc.id))
          .whereType<EmergencyServiceModel>()
          .toList();

      services.sort((a, b) {
        final byType = a.type.index.compareTo(b.type.index);
        return byType != 0 ? byType : a.id.compareTo(b.id);
      });

      return services;
    });
  }

  @override
  Future<String> create(EmergencyServiceModel service) async {
    final id = service.id.trim();

    if (id.isEmpty) throw ArgumentError('A Station ID is required.');

    final ref = _col.doc(id);

    // `set` would silently overwrite an existing station, so check and write
    // in one transaction: of two admins picking the same ID, one wins and the
    // other gets StationIdTakenException.
    await _firestore.runTransaction((tx) async {
      if ((await tx.get(ref)).exists) throw StationIdTakenException(id);

      tx.set(ref, {
        ...service.toMap(),
        'createdAt': FieldValue.serverTimestamp(),
      });
    });

    return id;
  }

  @override
  Future<void> update(EmergencyServiceModel service) {
    return _col.doc(service.id).update({
      ...service.toMap(),
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  @override
  Future<void> setActive(String id, bool isActive) {
    return _col.doc(id).update({
      'isActive': isActive,
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }
}
