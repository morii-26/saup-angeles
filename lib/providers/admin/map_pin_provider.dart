import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/utils/admin/department_style.dart';
import '/utils/map_pins/map_pin_sets.dart';
import '/utils/map_pins/pin_style.dart';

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
