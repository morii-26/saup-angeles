import '/models/admin/emergency_service_model.dart';

/// Thrown by [EmergencyServiceRepository.create] when a service already uses
/// the Station ID the admin typed.
class StationIdTakenException implements Exception {
  final String id;

  const StationIdTakenException(this.id);

  @override
  String toString() => 'Station ID "$id" is already in use.';
}

/// Thrown by [EmergencyServiceRepository.changeStationId] when the change is
/// refused (station not from Discover Stations, still active, already in use
/// by accounts or reports, bad format). [message] is safe to show.
class StationIdChangeBlockedException implements Exception {
  final String message;

  const StationIdChangeBlockedException(this.message);

  @override
  String toString() => message;
}

abstract class EmergencyServiceRepository {
  Stream<List<EmergencyServiceModel>> watchAll();

  /// Creates the service under the Station ID in [EmergencyServiceModel.id]
  /// (the admin's custom document ID) and returns it. Never overwrites:
  /// throws [StationIdTakenException] when that ID already exists.
  Future<String> create(EmergencyServiceModel service);

  Future<void> update(EmergencyServiceModel service);

  Future<void> setActive(String id, bool isActive);

  /// Moves a Discover-added station to a new Station ID. The server checks
  /// everything again: throws [StationIdTakenException] when [newId] is used
  /// (case-insensitively) and [StationIdChangeBlockedException] for every
  /// other refusal.
  Future<void> changeStationId(String oldId, String newId);
}
