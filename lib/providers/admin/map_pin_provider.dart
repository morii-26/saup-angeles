import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

import '/utils/admin/department_style.dart';
import '/utils/map_pins/map_pin_sets.dart';
import '/utils/map_pins/pin_style.dart';
import '/utils/map_pins/responder_pin_icon.dart';

/// Dispatcher map incident pins (dispatcher palette). Drawn once for the
/// app's lifetime. While loading, `.value` is null and the map falls back to
/// its plain PinConfig pins.
final incidentPinSetProvider = FutureProvider<IncidentPinSet>(
  (ref) => IncidentPinSet.build(colorOf: dispatcherIncidentColor),
);

/// Super Admin global map incident pins, in the Super Admin department
/// colours (Police blue, Fire red, Medical green).
final adminIncidentPinSetProvider = FutureProvider<IncidentPinSet>(
  (ref) => IncidentPinSet.build(colorOf: (type) => type.color),
);

/// Super Admin station pins.
final stationPinSetProvider = FutureProvider<StationPinSet>(
  (ref) => StationPinSet.build(colorOf: (type) => type.color),
);

/// The responder badge used by the Track Responder map (and its full-screen
/// view). Drawn once for the app's lifetime; while loading, `.value` is null
/// and the map falls back to a plain PinConfig in the same colour.
final responderPinIconProvider = FutureProvider<BitmapDescriptor>(
  (ref) => buildResponderPinIcon(),
);
