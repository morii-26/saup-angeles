import 'package:cloud_functions/cloud_functions.dart';

import '/models/admin/discovered_station.dart';
import 'station_discovery_repository.dart';

/// Talks to the `discoverEmergencyStations` and `importDiscoveredStations`
/// callables. The Google API key lives only on the server.
class FunctionsStationDiscoveryRepository
    implements StationDiscoveryRepository {
  final FirebaseFunctions _functions;

  FunctionsStationDiscoveryRepository({FirebaseFunctions? functions})
      : _functions = functions ?? FirebaseFunctions.instance;

  @override
  Future<DiscoveryResult> discover() async {
    final data = await _call(
      'discoverEmergencyStations',
      const {},
      timeout: const Duration(seconds: 120),
    );

    final stations = (data['candidates'] as List? ?? const [])
        .whereType<Map>()
        .map((m) => DiscoveredStation.tryFromMap(Map<String, dynamic>.from(m)))
        .whereType<DiscoveredStation>()
        .toList();

    return DiscoveryResult(
      stations: stations,
      stats: DiscoveryStats.fromMap(
        Map<String, dynamic>.from(data['stats'] as Map? ?? const {}),
      ),
      warnings: (data['warnings'] as List? ?? const []).cast<String>(),
    );
  }

  @override
  Future<StationImportResult> importStations(
    List<StationImportItem> items, {
    required bool isActive,
  }) async {
    final data = await _call(
      'importDiscoveredStations',
      {
        'items': [for (final i in items) i.toMap()],
        'isActive': isActive,
      },
      timeout: const Duration(seconds: 60),
    );

    return StationImportResult(
      batchId: data['batchId'] as String? ?? '',
      outcomes: (data['outcomes'] as List? ?? const [])
          .whereType<Map>()
          .map((m) =>
              StationImportOutcome.fromMap(Map<String, dynamic>.from(m)))
          .toList(),
    );
  }

  Future<Map<String, dynamic>> _call(
    String name,
    Map<String, dynamic> payload, {
    required Duration timeout,
  }) async {
    try {
      final result = await _functions
          .httpsCallable(name, options: HttpsCallableOptions(timeout: timeout))
          .call(payload);

      return Map<String, dynamic>.from(result.data as Map);
    } on FirebaseFunctionsException catch (e) {
      throw StationDiscoveryException(switch (e.code) {
        'permission-denied' =>
          'You do not have permission to manage emergency services.',
        'unauthenticated' => 'Your session expired. Sign in again.',
        'not-found' =>
          'The discovery service is not deployed yet. Deploy the Cloud '
              'Functions first.',
        _ => e.message ?? 'The request failed. Try again.',
      });
    }
  }
}
