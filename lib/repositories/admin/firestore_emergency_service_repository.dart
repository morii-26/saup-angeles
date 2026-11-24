import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';

import '/models/admin/emergency_service_model.dart';
import 'emergency_service_repository.dart';

class FirestoreEmergencyServiceRepository
    implements EmergencyServiceRepository {
  final FirebaseFirestore _firestore;
  final FirebaseFunctions _functions;

  FirestoreEmergencyServiceRepository({
    FirebaseFirestore? firestore,
    FirebaseFunctions? functions,
  })  : _firestore = firestore ?? FirebaseFirestore.instance,
        _functions = functions ?? FirebaseFunctions.instance;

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

  @override
  Future<void> changeStationId(String oldId, String newId) async {
    try {
      await _functions
          .httpsCallable(
            'changeDiscoveredStationId',
            options: HttpsCallableOptions(timeout: const Duration(seconds: 60)),
          )
          .call({'oldId': oldId, 'newId': newId});
    } on FirebaseFunctionsException catch (e) {
      switch (e.code) {
        case 'already-exists':
          throw StationIdTakenException(newId);
        case 'invalid-argument':
        case 'failed-precondition':
        case 'not-found':
          throw StationIdChangeBlockedException(
            e.message ?? 'The Station ID could not be changed.',
          );
        case 'permission-denied':
          throw const StationIdChangeBlockedException(
            'You do not have permission to change Station IDs.',
          );
        case 'unauthenticated':
          throw const StationIdChangeBlockedException(
            'Your session expired. Sign in again.',
          );
        case 'unavailable':
        case 'deadline-exceeded':
          throw const StationIdChangeBlockedException(
            'The server could not be reached. Try again.',
          );
        case 'unimplemented':
          throw const StationIdChangeBlockedException(
            'Changing a Station ID is not deployed yet. Deploy the Cloud '
            'Functions first.',
          );
        default:
          throw const StationIdChangeBlockedException(
            'The Station ID could not be changed. Try again.',
          );
      }
    }
  }
}
