import '/models/admin/emergency_service_model.dart';

/// Thrown by [EmergencyServiceRepository.create] when a service already uses
/// the Station ID the admin typed.
class StationIdTakenException implements Exception {
  final String id;

  const StationIdTakenException(this.id);

  @override
  String toString() => 'Station ID "$id" is already in use.';
}

abstract class EmergencyServiceRepository {
  Stream<List<EmergencyServiceModel>> watchAll();

  /// Creates the service under the Station ID in [EmergencyServiceModel.id]
  /// (the admin's custom document ID) and returns it. Never overwrites:
  /// throws [StationIdTakenException] when that ID already exists.
  Future<String> create(EmergencyServiceModel service);

  Future<void> update(EmergencyServiceModel service);

  Future<void> setActive(String id, bool isActive);
}
