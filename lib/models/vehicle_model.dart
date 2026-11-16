import 'package:cloud_firestore/cloud_firestore.dart';
import '/services/clock/app_clock.dart';

import '/enum/emergency_type.dart';
import '/enum/vehicle_type.dart';

/// `vehicles/{vehicleID}`: a station vehicle and the responders crewing it.
///
/// READ-ONLY on the client model. Vehicles are written only through
/// VehicleRepository, whose transactions keep [responderIDs] here in step
/// with `responders/{id}.assignedVehicleID`. A responder crews at most one
/// vehicle. Dispatching one crew member sends the whole crew (see
/// FirestoreResponderAssignmentRepository.dispatchResponder).
class VehicleModel {
  final String id;
  final String plateNumber;
  final String vehicleName;
  final VehicleType type;
  final EmergencyType department;

  /// The station that owns the vehicle ('' for pre-station dispatchers).
  final String serviceID;

  /// The crew: every responder whose `assignedVehicleID` is this vehicle.
  final List<String> responderIDs;

  final DateTime createdAt;

  const VehicleModel({
    required this.id,
    required this.plateNumber,
    required this.vehicleName,
    required this.type,
    required this.department,
    required this.createdAt,
    this.serviceID = '',
    this.responderIDs = const [],
  });

  int get crewCount => responderIDs.length;

  bool hasCrewMember(String responderId) => responderIDs.contains(responderId);

  /// "Ambulance 1 · ABC 1234".
  String get label => '$vehicleName · $plateNumber';

  /// Throws [FormatException] for a document with an unknown department or
  /// type, so the caller can skip it instead of misfiling it.
  factory VehicleModel.fromMap(Map<String, dynamic> map, String id) {
    final department = tryParseEmergencyType(map['department'] as String?);
    final type = tryParseVehicleType(map['type'] as String?);

    if (department == null || type == null) {
      throw FormatException('Vehicle $id has an unknown department or type.');
    }

    return VehicleModel(
      id: id,
      plateNumber: (map['plateNumber'] as String?)?.trim() ?? '',
      vehicleName: (map['vehicleName'] as String?)?.trim() ?? '',
      type: type,
      department: department,
      serviceID: (map['serviceID'] as String?)?.trim() ?? '',
      responderIDs: ((map['responderIDs'] as List?) ?? const [])
          .whereType<String>()
          .toList(),
      createdAt: (map['createdAt'] as Timestamp?)?.toDate() ?? AppClock.now(),
    );
  }
}
