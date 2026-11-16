import 'dart:math' as math;
import 'dart:ui' show Size;

import 'package:google_maps_flutter/google_maps_flutter.dart';

/// The geographic box the dispatcher's maps are locked to: Angeles City,
/// Pampanga, Philippines (approximate; widen it here if a station sits right
/// on the edge).
///
/// Google Maps' `cameraTargetBounds` only limits where the camera can PAN.
/// How far out the view can zoom is a separate setting, and a big window
/// zoomed out to a fixed level shows plenty of land beyond the box. So the
/// minimum zoom is worked out from the map's actual size ([minZoomFor]): the
/// lowest zoom at which the box still fills the whole view, which is the
/// level where nothing outside the city can be on screen.
class AngelesCityBounds {
  AngelesCityBounds._();

  static const double southLat = 15.1050;
  static const double westLng = 120.5200;
  static const double northLat = 15.1950;
  static const double eastLng = 120.6400;

  static final LatLngBounds bounds = LatLngBounds(
    southwest: const LatLng(southLat, westLng),
    northeast: const LatLng(northLat, eastLng),
  );

  static const LatLng center = LatLng(
    (southLat + northLat) / 2,
    (westLng + eastLng) / 2,
  );

  /// Closest street-level zoom the maps allow.
  static const double maxZoom = 19;

  /// Never lower than this, even for a tiny map, so a layout glitch (a
  /// zero-sized first frame) cannot ask for a world-sized view.
  static const double absoluteMinZoom = 12;

  // Web Mercator: metres per logical pixel at zoom 0 on the equator.
  static const double _metersPerPixelZoom0 = 156543.03392;
  static const double _metersPerDegreeLat = 110574;
  static const double _metersPerDegreeLngEquator = 111320;

  /// True when [point] is inside the box.
  static bool contains(LatLng point) =>
      point.latitude >= southLat &&
      point.latitude <= northLat &&
      point.longitude >= westLng &&
      point.longitude <= eastLng;

  /// [point] itself when it is inside the box, otherwise the city centre.
  /// Used for a starting camera that would otherwise sit outside the lock
  /// (for example the default Manila location).
  static LatLng keepInside(LatLng point) => contains(point) ? point : center;

  /// [position] with its target kept inside the box.
  static CameraPosition keepCameraInside(CameraPosition position) {
    final target = keepInside(position.target);

    if (identical(target, position.target)) return position;

    return CameraPosition(
      target: target,
      zoom: position.zoom,
      bearing: position.bearing,
      tilt: position.tilt,
    );
  }

  /// The smallest zoom at which a map of [viewport] logical pixels is fully
  /// covered by the box (so zooming out any further would show land outside
  /// Angeles City). Clamped to [absoluteMinZoom] .. [maxZoom].
  static double minZoomFor(Size viewport) {
    if (!viewport.width.isFinite ||
        !viewport.height.isFinite ||
        viewport.width <= 0 ||
        viewport.height <= 0) {
      return absoluteMinZoom;
    }

    final midLatRadians = (southLat + northLat) / 2 * math.pi / 180;
    final cosLat = math.cos(midLatRadians);

    final widthMeters =
        (eastLng - westLng) * _metersPerDegreeLngEquator * cosLat;
    final heightMeters = (northLat - southLat) * _metersPerDegreeLat;

    // metres per pixel at zoom z = zoom0 * cos(lat) / 2^z, and the view must
    // not span more metres than the box in either direction.
    double zoomToFit(double pixels, double meters) =>
        math.log(_metersPerPixelZoom0 * cosLat * pixels / meters) / math.ln2;

    final needed = math.max(
      zoomToFit(viewport.width, widthMeters),
      zoomToFit(viewport.height, heightMeters),
    );

    // A hair above the exact value so rounding never lets an edge show.
    return (needed + 0.02).clamp(absoluteMinZoom, maxZoom);
  }
}
