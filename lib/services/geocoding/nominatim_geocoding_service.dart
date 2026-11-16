import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '/models/admin/place_result.dart';
import 'geocoding_service.dart';

/// OpenStreetMap Nominatim. Free, no API key, and CORS-enabled, so it works
/// straight from Flutter web.
///
/// Public-instance usage policy: at most 1 request per second and no
/// search-as-you-type. The picker therefore searches only on Enter / the
/// search button, and the ViewModel spaces requests at least one second apart.
/// For heavy production use, self-host Nominatim or move to a paid geocoder.
class NominatimGeocodingService implements GeocodingService {
  static const _host = 'nominatim.openstreetmap.org';

  /// Restricts results to these countries (ISO 3166-1 alpha-2, comma
  /// separated). Set to null to search worldwide.
  final String? countryCodes;

  final http.Client _client;

  NominatimGeocodingService({this.countryCodes = 'ph', http.Client? client})
      : _client = client ?? http.Client();

  @override
  Future<List<PlaceResult>> search(String query) async {
    final uri = Uri.https(_host, '/search', {
      'q': query,
      'format': 'jsonv2',
      'limit': '6',
      'countrycodes': ?countryCodes,
    });

    final body = await _get(uri);

    if (body is! List) return const [];

    final results = <PlaceResult>[];

    for (final item in body) {
      if (item is! Map) continue;

      final lat = double.tryParse('${item['lat']}');
      final lon = double.tryParse('${item['lon']}');

      if (lat == null || lon == null) continue;

      final displayName = (item['display_name'] as String?) ?? '';

      results.add(
        PlaceResult(
          name: (item['name'] as String?)?.trim().isNotEmpty == true
              ? item['name'] as String
              : displayName.split(',').first.trim(),
          displayName: displayName,
          latitude: lat,
          longitude: lon,
        ),
      );
    }

    return results;
  }

  @override
  Future<String?> reverse(double latitude, double longitude) async {
    final uri = Uri.https(_host, '/reverse', {
      'lat': '$latitude',
      'lon': '$longitude',
      'format': 'jsonv2',
      'zoom': '18',
    });

    final body = await _get(uri);

    if (body is! Map) return null;

    // Nominatim answers {"error": "Unable to geocode"} in the middle of
    // the ocean, for example.
    return body['display_name'] as String?;
  }

  Future<dynamic> _get(Uri uri) async {
    final http.Response response;

    try {
      response = await _client
          .get(uri, headers: {'Accept-Language': 'en'})
          .timeout(const Duration(seconds: 10));
    } on TimeoutException {
      throw const GeocodingException('The search timed out. Try again.');
    } catch (_) {
      throw const GeocodingException(
        'Could not reach the search service. Check your connection.',
      );
    }

    if (response.statusCode == 429) {
      throw const GeocodingException(
        'Too many searches. Wait a few seconds and try again.',
      );
    }

    if (response.statusCode != 200) {
      throw GeocodingException(
        'The search service returned an error (${response.statusCode}).',
      );
    }

    return jsonDecode(utf8.decode(response.bodyBytes));
  }
}
