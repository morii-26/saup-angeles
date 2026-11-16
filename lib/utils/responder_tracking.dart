import 'package:firebase_core/firebase_core.dart' show FirebaseException;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

import '/models/responder_location_model.dart';
import 'eta_calculator.dart';

enum ResponderTrackingStatus {
  /// Waiting for the first answer from the Realtime Database.
  connecting,

  /// Connected, but the responder's app has not written a position.
  waiting,

  /// A recent position is available.
  live,

  /// There is a position, but it has not been updated for a while.
  stale,

  /// The listener failed (for example denied by the database rules).
  unavailable,
}

/// What the ETA card shows for a dispatched report: how current the
/// responder's position is, plus distance and ETA to the incident.
class ResponderTracking {
  const ResponderTracking({
    required this.status,
    this.eta,
    this.age,
    this.error,
  });

  final ResponderTrackingStatus status;

  /// Distance and travel time from the last known position. Null until a
  /// position exists. Still set when [status] is stale (last known values).
  final EtaEstimate? eta;

  /// Time since the responder's device last wrote its position.
  final Duration? age;

  /// Why the listener failed. Set only when [status] is unavailable.
  final Object? error;

  /// No update for this long counts as stale.
  static const staleAfter = Duration(minutes: 2);

  factory ResponderTracking.from({
    required AsyncValue<ResponderLocationModel?> location,
    required LatLng incident,
    DateTime? now,
  }) {
    final position = location.value;

    if (position == null) {
      if (location.hasError) {
        return ResponderTracking(
          status: ResponderTrackingStatus.unavailable,
          error: location.error,
        );
      }

      return ResponderTracking(
        status: location.isLoading
            ? ResponderTrackingStatus.connecting
            : ResponderTrackingStatus.waiting,
      );
    }

    final eta = EtaCalculator.estimate(
      LatLng(position.latitude, position.longitude),
      incident,
    );

    // The responder's clock can be slightly ahead of this browser's; never
    // report a negative age.
    var age = position.age(now);

    if (age != null && age.isNegative) age = Duration.zero;

    final stale = age != null && age > staleAfter;

    return ResponderTracking(
      status:
          stale ? ResponderTrackingStatus.stale : ResponderTrackingStatus.live,
      eta: eta,
      age: age,
    );
  }

  /// "Assigned responder status" line.
  String get statusLabel {
    switch (status) {
      case ResponderTrackingStatus.connecting:
        return 'Connecting...';
      case ResponderTrackingStatus.waiting:
        return 'Waiting for the responder\'s location';
      case ResponderTrackingStatus.unavailable:
        return 'Live tracking unavailable';
      case ResponderTrackingStatus.live:
        return eta!.isArriving ? 'Arriving at the scene' : 'En route';
      case ResponderTrackingStatus.stale:
        return 'Last seen ${_ago(age!)}';
    }
  }

  /// One line saying what went wrong when [status] is unavailable, so the
  /// banner is not a dead end. Null in every other state.
  String? get unavailableHint {
    if (status != ResponderTrackingStatus.unavailable) return null;

    final e = error;

    if (e is FirebaseException) {
      switch (e.code) {
        case 'permission-denied':
        case 'permission_denied':
          return 'Denied by the Realtime Database rules: signed-in '
              'dispatchers need read access to responderLocations/{reportID}/{responderID}.';
        case 'unavailable':
        case 'network-error':
        case 'disconnected':
          return 'Could not reach the Realtime Database. Check the '
              'connection.';
        default:
          return 'Realtime Database error (${e.code}).';
      }
    }

    return e == null ? null : 'Realtime Database error: $e';
  }

  /// "Updated 12s ago", or empty when the update time is unknown.
  String get updatedLabel {
    final a = age;

    if (a == null || status == ResponderTrackingStatus.unavailable) return '';

    if (a.inSeconds < 5) return 'Updated just now';

    return 'Updated ${_ago(a)}';
  }

  static String _ago(Duration d) {
    if (d.inSeconds < 60) return '${d.inSeconds}s ago';
    if (d.inMinutes < 60) return '${d.inMinutes} min ago';

    final h = d.inHours;
    final m = d.inMinutes % 60;

    return m == 0 ? '${h}h ago' : '${h}h ${m}m ago';
  }
}