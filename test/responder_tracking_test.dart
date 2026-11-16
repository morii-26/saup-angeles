import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

import 'package:capstone_web/models/responder_location_model.dart';
import 'package:capstone_web/utils/responder_tracking.dart';

void main() {
  const incident = LatLng(15.1621588, 120.5939954);
  final now = DateTime(2026, 10, 10, 14, 40, 0);

  ResponderLocationModel location({
    double lat = 15.1700,
    double lng = 120.6000,
    DateTime? updatedAt,
  }) =>
      ResponderLocationModel(
        reportID: 'r1',
        responderID: 'resp',
        userID: 'u',
        latitude: lat,
        longitude: lng,
        updatedAt: updatedAt,
      );

  group('ResponderTracking.from', () {
    test('loading is "connecting"', () {
      final t = ResponderTracking.from(
        location: const AsyncLoading(),
        incident: incident,
        now: now,
      );

      expect(t.status, ResponderTrackingStatus.connecting);
      expect(t.eta, isNull);
    });

    test('no node is "waiting"', () {
      final t = ResponderTracking.from(
        location: const AsyncData(null),
        incident: incident,
        now: now,
      );

      expect(t.status, ResponderTrackingStatus.waiting);
      expect(t.statusLabel, contains('Waiting'));
    });

    test('an error is "unavailable"', () {
      final t = ResponderTracking.from(
        location: AsyncError<ResponderLocationModel?>('denied', StackTrace.empty),
        incident: incident,
        now: now,
      );

      expect(t.status, ResponderTrackingStatus.unavailable);
      expect(t.updatedLabel, isEmpty);
    });

    test('a fresh position is live with an ETA', () {
      final t = ResponderTracking.from(
        location: AsyncData(
          location(updatedAt: now.subtract(const Duration(seconds: 12))),
        ),
        incident: incident,
        now: now,
      );

      expect(t.status, ResponderTrackingStatus.live);
      expect(t.statusLabel, 'En route');
      expect(t.eta!.distanceMeters, greaterThan(500));
      expect(t.updatedLabel, 'Updated 12s ago');
    });

    test('a position older than 2 minutes is stale but keeps its ETA', () {
      final t = ResponderTracking.from(
        location: AsyncData(
          location(updatedAt: now.subtract(const Duration(minutes: 5))),
        ),
        incident: incident,
        now: now,
      );

      expect(t.status, ResponderTrackingStatus.stale);
      expect(t.statusLabel, 'Last seen 5 min ago');
      expect(t.eta, isNotNull);
    });

    test('at the incident the responder is arriving', () {
      final t = ResponderTracking.from(
        location: AsyncData(
          location(
            lat: incident.latitude,
            lng: incident.longitude,
            updatedAt: now,
          ),
        ),
        incident: incident,
        now: now,
      );

      expect(t.statusLabel, 'Arriving at the scene');
      expect(t.eta!.durationLabel, 'Arriving now');
    });

    test('a responder clock ahead of ours is not negative or stale', () {
      final t = ResponderTracking.from(
        location: AsyncData(
          location(updatedAt: now.add(const Duration(minutes: 3))),
        ),
        incident: incident,
        now: now,
      );

      expect(t.age, Duration.zero);
      expect(t.status, ResponderTrackingStatus.live);
      expect(t.updatedLabel, 'Updated just now');
    });

    test('an unknown update time is treated as live', () {
      final t = ResponderTracking.from(
        location: AsyncData(location()),
        incident: incident,
        now: now,
      );

      expect(t.status, ResponderTrackingStatus.live);
      expect(t.updatedLabel, isEmpty);
    });
  });
}
