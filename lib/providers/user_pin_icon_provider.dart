import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

import '/utils/user_pin_icon.dart';

/// The user pin bitmap, drawn once and cached for the app's lifetime.
/// While it loads (or if drawing fails) the map falls back to a plain
/// PinConfig pin in the same colour.
final userPinIconProvider = FutureProvider<BitmapDescriptor>(
  (ref) => buildUserPinIcon(),
);