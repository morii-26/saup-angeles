import '/enum/emergency_type.dart';
import '/enum/vehicle_type.dart';
import '/models/vehicle_model.dart';

/// Why a vehicle change was refused. [message] is plain language for the
/// dispatcher.
class VehicleChangeException implements Exception {
  final String message;

  const VehicleChangeException(this.message);

  @override
  String toString() => message;
}

abstract class VehicleRepository {
  EmergencyType get department;

  /// Live list of this dispatcher's vehicles (their department and station),
  /// sorted by name.
  Stream<List<VehicleModel>> watchVehicles();

  /// Creates a vehicle with an empty crew and returns its id. [plateNumber]
  /// must already be normalized (see VehicleViewModel.normalizePlate).
  Future<String> createVehicle({
    required String plateNumber,
    required String vehicleName,
    required VehicleType type,
  });

  Future<void> updateVehicle(
    String vehicleId, {
    required String plateNumber,
    required String vehicleName,
    required VehicleType type,
  });

  /// Deletes the vehicle and frees its crew (their `assignedVehicleID` is
  /// cleared).
  Future<void> deleteVehicle(String vehicleId);

  /// Puts a responder on [vehicleId]'s crew, or takes them off any vehicle
  /// when it is null. A responder already on another vehicle is moved: they
  /// leave the old crew in the same transaction. Refused while the responder
  /// is out on an incident (their crew went with them).
  Future<void> assignResponder(String responderId, {required String? vehicleId});
}
