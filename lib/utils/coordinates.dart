import 'package:google_maps_flutter/google_maps_flutter.dart';

/// A finite number from text typed into a coordinate field, or null.
/// (`double.tryParse` accepts "NaN" and "Infinity"; those are rejected.)
double? parseCoordinate(String? text) {
  final value = double.tryParse((text ?? '').trim());

  return (value != null && value.isFinite) ? value : null;
}

/// A valid point from the two coordinate fields, or null while either is
/// empty, not a number, or outside -90..90 / -180..180.
LatLng? parseLatLng(String? latText, String? lngText) {
  final lat = parseCoordinate(latText);
  final lng = parseCoordinate(lngText);

  if (lat == null || lng == null) return null;
  if (lat < -90 || lat > 90 || lng < -180 || lng > 180) return null;

  return LatLng(lat, lng);
}

/// Same spot at the precision the form shows (6 decimals, about 0.1 m).
bool sameSpot(LatLng a, LatLng b) {
  return (a.latitude - b.latitude).abs() < 0.0000005 &&
      (a.longitude - b.longitude).abs() < 0.0000005;
}
