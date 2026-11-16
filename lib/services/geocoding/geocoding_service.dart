import '/models/admin/place_result.dart';

class GeocodingException implements Exception {
  final String message;

  const GeocodingException(this.message);

  @override
  String toString() => message;
}

/// Place search + reverse geocoding. The picker only depends on this, so the
/// provider (Nominatim today) can be swapped for Google Places or Mapbox
/// without touching any UI or ViewModel.
abstract class GeocodingService {
  /// Searches by place name or address. Throws [GeocodingException].
  Future<List<PlaceResult>> search(String query);

  /// Formatted address for a coordinate, or null if none is known.
  Future<String?> reverse(double latitude, double longitude);
}
