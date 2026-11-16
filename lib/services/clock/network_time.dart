import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:intl/intl.dart';

/// Asks the web server (Firebase Hosting) what time it is, using the `Date`
/// header of a tiny request to this app's own address. No extra setup or
/// Cloud Function needed, and it is the same server clock for everyone.
///
/// Returns "network time minus device time" in milliseconds, or null when it
/// can't be worked out (offline, not running on the web, no usable header).
/// Accurate to about a second, which is plenty for dashboards and schedules.
Future<int?> fetchNetworkOffsetMs() async {
  if (!kIsWeb) return null;

  try {
    final base = Uri.base;

    if (base.scheme != 'http' && base.scheme != 'https') return null;

    // Same origin, so the browser lets us read the Date header. The changing
    // query string keeps a cache from answering with an old copy.
    final sentAt = DateTime.now().millisecondsSinceEpoch;
    final uri = Uri.parse(
      '${base.origin}/?_clock=$sentAt',
    );

    final response = await http.head(uri).timeout(const Duration(seconds: 8));
    final receivedAt = DateTime.now().millisecondsSinceEpoch;

    final dateHeader = response.headers['date'];

    if (dateHeader == null) return null;

    final serverDate = DateFormat(
      "EEE, dd MMM yyyy HH:mm:ss 'GMT'",
      'en_US',
    ).parseUtc(dateHeader);

    if (serverDate.year < 2020 || serverDate.year > 2100) return null;

    // A CDN may answer from its cache: Age says how many seconds old that
    // copy of the response is.
    final ageSeconds = int.tryParse(response.headers['age'] ?? '') ?? 0;

    // The Date header is whole seconds, so add half a second to centre it.
    final serverMs = serverDate.millisecondsSinceEpoch + ageSeconds * 1000 + 500;

    // Assume the server stamped the response halfway through the round trip.
    final deviceMidpoint = sentAt + ((receivedAt - sentAt) ~/ 2);

    return serverMs - deviceMidpoint;
  } catch (_) {
    return null;
  }
}
