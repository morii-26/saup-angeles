import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/providers/admin/emergency_service_provider.dart';

/// Street address for a report's coordinates, looked up once when the report
/// dialog opens and cached while the dialog is open.
///
/// Best effort: resolves to null (never throws) when the geocoder is slow,
/// offline or knows nothing there, so the dialog shows its coordinates and
/// landmark instead. Nominatim's public instance asks for at most one request
/// per second; one lookup per opened dialog stays well inside that.
final reportAddressProvider = FutureProvider.autoDispose
    .family<String?, ({double latitude, double longitude})>((ref, point) async {
  try {
    final address = await ref
        .read(geocodingServiceProvider)
        .reverse(point.latitude, point.longitude)
        .timeout(const Duration(seconds: 6));

    final trimmed = address?.trim() ?? '';

    return trimmed.isEmpty ? null : trimmed;
  } catch (_) {
    return null;
  }
});
