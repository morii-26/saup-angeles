/// Parsing and validation of coordinates typed or pasted on the "Log SMS
/// Report" form (the "Enter coordinates" box next to the map). Plain decimal
/// degrees only (15.1621588), so what the dispatcher types is exactly what
/// is stored.
library;

final _decimal = RegExp(r'^[+-]?(\d+\.?\d*|\.\d+)$');

double? _parse(String raw) {
  final text = raw.trim();

  if (!_decimal.hasMatch(text)) return null;

  final value = double.tryParse(text);

  if (value == null || value.isNaN || value.isInfinite) return null;

  return value;
}

/// The latitude in degrees, or null when [raw] is not a number between -90
/// and 90.
double? parseLatitude(String raw) {
  final v = _parse(raw);

  return v != null && v >= -90 && v <= 90 ? v : null;
}

/// The longitude in degrees, or null when [raw] is not a number between -180
/// and 180.
double? parseLongitude(String raw) {
  final v = _parse(raw);

  return v != null && v >= -180 && v <= 180 ? v : null;
}

/// Message for the Latitude box, or null when it is valid.
/// [longitudeRaw] lets it notice the two numbers being swapped.
String? latitudeError(String raw, {String longitudeRaw = ''}) {
  if (raw.trim().isEmpty) return 'Enter the latitude';

  final v = _parse(raw);

  if (v == null) return 'Numbers only, for example 15.1621588';

  if (v < -90 || v > 90) {
    final other = _parse(longitudeRaw);
    final swapped = other != null && other >= -90 && other <= 90;

    return swapped
        ? 'Latitude must be between -90 and 90. Are the two swapped?'
        : 'Latitude must be between -90 and 90';
  }

  return null;
}

/// Message for the Longitude box, or null when it is valid.
String? longitudeError(String raw) {
  if (raw.trim().isEmpty) return 'Enter the longitude';

  final v = _parse(raw);

  if (v == null) return 'Numbers only, for example 120.5939954';

  if (v < -180 || v > 180) return 'Longitude must be between -180 and 180';

  return null;
}

final _pair = RegExp(
  r'^\s*([+-]?\d+(?:\.\d+)?)\s*[,;\s]\s*([+-]?\d+(?:\.\d+)?)\s*$',
);

/// Splits a pasted "15.1621588, 120.5939954" into its two numbers, so a
/// dispatcher can paste the pair into the Latitude box. Null when [text] is
/// not exactly two numbers.
({String latitude, String longitude})? splitCoordinatePair(String text) {
  final match = _pair.firstMatch(text);

  if (match == null) return null;

  return (latitude: match.group(1)!, longitude: match.group(2)!);
}

/// Reads a "15.1621588, 120.5939954" pair (comma, semicolon or space between
/// the two numbers) into a valid latitude and longitude, or null when it is
/// not exactly two readable numbers in range.
({double latitude, double longitude})? parseCoordinateEntry(String raw) {
  final pair = splitCoordinatePair(raw);

  if (pair == null) return null;

  final lat = parseLatitude(pair.latitude);
  final lng = parseLongitude(pair.longitude);

  if (lat == null || lng == null) return null;

  return (latitude: lat, longitude: lng);
}

/// Rough bounds of the Philippines, used only to warn about a likely typo
/// (this system serves the Philippines). Never blocks a report.
bool isWithinPhilippines(double latitude, double longitude) =>
    latitude >= 4.0 &&
    latitude <= 22.0 &&
    longitude >= 116.0 &&
    longitude <= 128.0;
