/// Latitude/longitude pulled out of pasted text.
typedef LatLngPair = ({double latitude, double longitude});

final _coordPair = RegExp(r'^\s*(-?\d{1,3}(?:\.\d+)?)\s*,\s*(-?\d{1,3}(?:\.\d+)?)\s*$');
final _placePin = RegExp(r'!3d(-?\d+(?:\.\d+)?)!4d(-?\d+(?:\.\d+)?)');
final _atView = RegExp(r'@(-?\d+(?:\.\d+)?),(-?\d+(?:\.\d+)?)');
final _placePath = RegExp(r'/(?:place|search)/(-?\d+(?:\.\d+)?),\+?(-?\d+(?:\.\d+)?)');

const _coordParams = ['q', 'query', 'll', 'center', 'destination', 'daddr', 'sll'];

LatLngPair? _validated(String lat, String lng) {
  final latitude = double.tryParse(lat);
  final longitude = double.tryParse(lng);

  if (latitude == null || longitude == null) return null;
  if (latitude < -90 || latitude > 90) return null;
  if (longitude < -180 || longitude > 180) return null;

  return (latitude: latitude, longitude: longitude);
}

/// Extracts coordinates from a Google Maps link or a bare "lat, lng" pair.
///
/// Handles `?q=lat,lng`, `?ll=`, `?query=`, `/place/lat,lng`, `@lat,lng,zoom`
/// and the `!3d..!4d..` pin form. Returns null for anything else, including
/// plain addresses and short links (maps.app.goo.gl), which can't be expanded
/// from the browser without a server.
LatLngPair? parseGoogleMapsLatLng(String input) {
  final text = input.trim();
  if (text.isEmpty) return null;

  final bare = _coordPair.firstMatch(text);
  if (bare != null) return _validated(bare.group(1)!, bare.group(2)!);

  // The pin location beats the viewport centre (@...) when both are present.
  final pin = _placePin.firstMatch(text);
  if (pin != null) return _validated(pin.group(1)!, pin.group(2)!);

  final uri = Uri.tryParse(text);
  if (uri != null) {
    for (final key in _coordParams) {
      final raw = uri.queryParameters[key];
      if (raw == null) continue;

      final value = raw.replaceFirst(RegExp(r'^loc:', caseSensitive: false), '');
      final match = _coordPair.firstMatch(value);
      if (match != null) return _validated(match.group(1)!, match.group(2)!);
    }
  }

  final path = _placePath.firstMatch(text);
  if (path != null) return _validated(path.group(1)!, path.group(2)!);

  final at = _atView.firstMatch(text);
  if (at != null) return _validated(at.group(1)!, at.group(2)!);

  return null;
}