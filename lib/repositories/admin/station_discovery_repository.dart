import '/models/admin/discovered_station.dart';

/// Thrown with a message that is safe to show the Super Admin.
class StationDiscoveryException implements Exception {
  final String message;

  const StationDiscoveryException(this.message);

  @override
  String toString() => message;
}

abstract class StationDiscoveryRepository {
  /// Asks Google Places (through a Cloud Function) for emergency stations in
  /// Angeles City. Read-only: nothing is saved.
  Future<DiscoveryResult> discover();

  /// Creates new stations and/or links Google places to existing ones.
  /// New stations start inactive unless [isActive] is true.
  Future<StationImportResult> importStations(
    List<StationImportItem> items, {
    required bool isActive,
  });
}
