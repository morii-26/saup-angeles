/// One geocoder hit: a named place with coordinates and a formatted address.
class PlaceResult {
  final String name;
  final String displayName;
  final double latitude;
  final double longitude;

  const PlaceResult({
    required this.name,
    required this.displayName,
    required this.latitude,
    required this.longitude,
  });
}
