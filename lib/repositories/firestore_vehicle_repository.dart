import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';

import '/enum/emergency_type.dart';
import '/enum/vehicle_type.dart';
import '/models/vehicle_model.dart';
import 'vehicle_repository.dart';

class FirestoreVehicleRepository implements VehicleRepository {
  final FirebaseFirestore _firestore;
  final FirebaseAuth _auth;

  @override
  final EmergencyType department;

  /// The signed-in dispatcher's station. Empty only for dispatchers created
  /// before stations existed; those fall back to department-wide.
  final String agencyId;

  FirestoreVehicleRepository({
    required this.department,
    this.agencyId = '',
    FirebaseFirestore? firestore,
    FirebaseAuth? auth,
  }) : _firestore = firestore ?? FirebaseFirestore.instance,
       _auth = auth ?? FirebaseAuth.instance;

  CollectionReference<Map<String, dynamic>> get _vehicles =>
      _firestore.collection('vehicles');

  CollectionReference<Map<String, dynamic>> get _responders =>
      _firestore.collection('responders');

  //--------------------------------------------------------------------------
  // SCOPE CHECKS (firestore.rules enforce the same on the server)
  //--------------------------------------------------------------------------

  void _requireVehicleInScope(Map<String, dynamic>? data) {
    if (data == null) {
      throw const VehicleChangeException('This vehicle no longer exists.');
    }

    if (data['department'] != department.name) {
      throw const VehicleChangeException(
        'You can only manage vehicles of your own department.',
      );
    }

    final station = ((data['serviceID'] as String?) ?? '').trim();

    if (agencyId.isNotEmpty && station != agencyId) {
      throw const VehicleChangeException(
        'You can only manage vehicles of your own station.',
      );
    }
  }

  String _responderStation(Map<String, dynamic> data) {
    final service = (data['serviceID'] as String?)?.trim() ?? '';

    if (service.isNotEmpty) return service;

    return ((data['assignedAgencyID'] as String?) ?? '').trim();
  }

  void _requireResponderInScope(
    Map<String, dynamic>? data, {
    required bool adding,
  }) {
    if (data == null) {
      throw const VehicleChangeException('This responder no longer exists.');
    }

    if (data['department'] != department.name) {
      throw const VehicleChangeException(
        'You can only manage responders of your own department.',
      );
    }

    if (agencyId.isNotEmpty && _responderStation(data) != agencyId) {
      throw const VehicleChangeException(
        'You can only manage responders of your own station.',
      );
    }

    if (data['accountType'] == 'partner' || data['isDummy'] == true) {
      throw const VehicleChangeException(
        'Partner officers cannot crew a vehicle.',
      );
    }

    if (adding && data['isActive'] == false) {
      throw const VehicleChangeException(
        'This account is inactive. Activate it first.',
      );
    }
  }

  //--------------------------------------------------------------------------
  // WATCH
  //--------------------------------------------------------------------------

  @override
  Stream<List<VehicleModel>> watchVehicles() {
    Query<Map<String, dynamic>> query =
        _vehicles.where('department', isEqualTo: department.name);

    // Equality filters only, so no composite index is needed.
    if (agencyId.isNotEmpty) {
      query = query.where('serviceID', isEqualTo: agencyId);
    }

    return query.snapshots().map((snapshot) {
      final vehicles = <VehicleModel>[];

      for (final doc in snapshot.docs) {
        try {
          vehicles.add(VehicleModel.fromMap(doc.data(), doc.id));
        } catch (e) {
          // One malformed document must not blank the whole list.
          debugPrint('[VEHICLES] Skipped ${doc.id}: $e');
        }
      }

      vehicles.sort(
        (a, b) =>
            a.vehicleName.toLowerCase().compareTo(b.vehicleName.toLowerCase()),
      );

      return vehicles;
    });
  }

  //--------------------------------------------------------------------------
  // CREATE / UPDATE / DELETE
  //--------------------------------------------------------------------------

  /// One plate per station. Checked inside the same transaction that writes,
  /// but a query cannot run in a client transaction, so this is read first:
  /// two dispatchers adding the same plate at the same instant could both
  /// pass. The plate is shown, never used as a key, so that is tolerated.
  Future<void> _requirePlateFree(String plateNumber, {String? exceptId}) async {
    Query<Map<String, dynamic>> query =
        _vehicles.where('plateNumber', isEqualTo: plateNumber);

    if (agencyId.isNotEmpty) {
      query = query.where('serviceID', isEqualTo: agencyId);
    } else {
      query = query.where('department', isEqualTo: department.name);
    }

    final found = await query.get();

    if (found.docs.any((d) => d.id != exceptId)) {
      throw const VehicleChangeException(
        'A vehicle with this plate number already exists.',
      );
    }
  }

  @override
  Future<String> createVehicle({
    required String plateNumber,
    required String vehicleName,
    required VehicleType type,
  }) async {
    if (!allowedVehicleTypesFor(department).contains(type)) {
      throw const VehicleChangeException(
        'That vehicle type is not available to your department.',
      );
    }

    await _requirePlateFree(plateNumber);

    final ref = _vehicles.doc();

    await ref.set({
      'plateNumber': plateNumber,
      'vehicleName': vehicleName,
      'type': type.name,
      'department': department.name,
      'serviceID': agencyId,
      'responderIDs': <String>[],
      'createdBy': _auth.currentUser?.uid ?? '',
      'createdAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
    });

    return ref.id;
  }

  @override
  Future<void> updateVehicle(
    String vehicleId, {
    required String plateNumber,
    required String vehicleName,
    required VehicleType type,
  }) async {
    if (!allowedVehicleTypesFor(department).contains(type)) {
      throw const VehicleChangeException(
        'That vehicle type is not available to your department.',
      );
    }

    await _requirePlateFree(plateNumber, exceptId: vehicleId);

    final ref = _vehicles.doc(vehicleId);

    await _firestore.runTransaction((tx) async {
      _requireVehicleInScope((await tx.get(ref)).data());

      tx.update(ref, {
        'plateNumber': plateNumber,
        'vehicleName': vehicleName,
        'type': type.name,
        'updatedAt': FieldValue.serverTimestamp(),
      });
    });
  }

  @override
  Future<void> deleteVehicle(String vehicleId) async {
    final ref = _vehicles.doc(vehicleId);

    await _firestore.runTransaction((tx) async {
      final snapshot = await tx.get(ref);

      // Already gone (another dispatcher deleted it): nothing to do.
      if (!snapshot.exists) return;

      final data = snapshot.data();

      _requireVehicleInScope(data);

      final crewIds = ((data?['responderIDs'] as List?) ?? const [])
          .whereType<String>()
          .toList();

      // All reads before any write.
      final crew = <DocumentSnapshot<Map<String, dynamic>>>[];

      for (final id in crewIds) {
        crew.add(await tx.get(_responders.doc(id)));
      }

      for (final member in crew) {
        // Only free members who still point at THIS vehicle.
        if (member.exists && member.data()?['assignedVehicleID'] == vehicleId) {
          tx.update(member.reference, {'assignedVehicleID': ''});
        }
      }

      tx.delete(ref);
    });
  }

  //--------------------------------------------------------------------------
  // CREW
  //--------------------------------------------------------------------------

  @override
  Future<void> assignResponder(
    String responderId, {
    required String? vehicleId,
  }) async {
    final responderRef = _responders.doc(responderId);
    final targetId = vehicleId ?? '';

    await _firestore.runTransaction((tx) async {
      // ---- reads ----
      final responderSnap = await tx.get(responderRef);
      final responder = responderSnap.data();

      _requireResponderInScope(responder, adding: targetId.isNotEmpty);

      final currentId = (responder?['assignedVehicleID'] as String?) ?? '';

      // Already where they should be.
      if (currentId == targetId) return;

      // A responder who is out on an incident went with their crew. Moving
      // them now would leave the vehicle's record and the incident
      // disagreeing about who is aboard.
      if (((responder?['currentReportID'] as String?) ?? '').isNotEmpty) {
        throw const VehicleChangeException(
          'This responder is on an incident. Change their vehicle after the '
          'response ends.',
        );
      }

      DocumentSnapshot<Map<String, dynamic>>? oldSnap;

      if (currentId.isNotEmpty) {
        oldSnap = await tx.get(_vehicles.doc(currentId));
      }

      DocumentSnapshot<Map<String, dynamic>>? newSnap;

      if (targetId.isNotEmpty) {
        newSnap = await tx.get(_vehicles.doc(targetId));

        _requireVehicleInScope(newSnap.data());
      }

      // ---- writes ----
      if (oldSnap != null && oldSnap.exists) {
        tx.update(oldSnap.reference, {
          'responderIDs': FieldValue.arrayRemove([responderId]),
          'updatedAt': FieldValue.serverTimestamp(),
        });
      }

      if (newSnap != null) {
        tx.update(newSnap.reference, {
          'responderIDs': FieldValue.arrayUnion([responderId]),
          'updatedAt': FieldValue.serverTimestamp(),
        });
      }

      tx.update(responderRef, {'assignedVehicleID': targetId});
    });
  }
}
