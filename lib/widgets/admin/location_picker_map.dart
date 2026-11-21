import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

import '/models/admin/place_result.dart';
import '/providers/admin/emergency_service_provider.dart';
import '/utils/angeles_city_bounds.dart';
import '/utils/app_colors.dart';
import '/utils/map_circles.dart' show kMaxAccuracyRadiusMeters;

/// Where the map opens when the service has no location yet.
const LatLng kDefaultStationCenter = LatLng(15.1450, 120.5887);

/// Shown when a tap, a drop or a search result is outside Angeles City.
const String kOutsideAngelesCityMessage =
    'That spot is outside Angeles City. Pick a place inside the city.';

/// Map with a place-search bar floating over it. Selecting a result flies to
/// it and drops the marker; tapping the map or dragging the marker adjusts
/// the point. All state lives in [locationPickerProvider].
class LocationPickerMap extends ConsumerStatefulWidget {
  /// Existing location when editing, otherwise null.
  final LatLng? initialPoint;

  /// Placeholder of the search bar; each caller words it for what is being
  /// picked (a station, the scene of an incident...).
  final String searchHint;

  /// Locks the map to Angeles City, the same box the dispatcher and Super
  /// Admin maps use ([AngelesCityBounds]): the camera cannot pan or zoom out
  /// past it, and a tap, a dropped pin or a search result outside it is
  /// refused with a note instead of moving the pin. Off by default (the
  /// station form picks a place anywhere).
  final bool restrictToAngelesCity;

  /// GPS accuracy of the pin in metres. When set, a translucent circle of
  /// that radius is drawn around the pin (capped at
  /// [kMaxAccuracyRadiusMeters], like the incident maps).
  final double? accuracyMeters;

  const LocationPickerMap({
    super.key,
    this.initialPoint,
    this.searchHint = 'Search a station name or address',
    this.restrictToAngelesCity = false,
    this.accuracyMeters,
  });

  @override
  ConsumerState<LocationPickerMap> createState() => _LocationPickerMapState();
}

class _LocationPickerMapState extends ConsumerState<LocationPickerMap> {
  final _searchController = TextEditingController();
  GoogleMapController? _controller;
  MapType _mapType = MapType.normal;

  // Bumped when a dragged pin is dropped outside the lock: the marker gets a
  // new id, so the map rebuilds it at the real (inside) point instead of
  // leaving it where it was dropped.
  int _pinRevision = 0;

  bool _inside(LatLng point) =>
      !widget.restrictToAngelesCity || AngelesCityBounds.contains(point);

  void _refuse() {
    ref.read(locationPickerProvider.notifier).notify(kOutsideAngelesCityMessage);
  }

  void _onMapTap(LatLng point) {
    if (!_inside(point)) return _refuse();

    ref.read(locationPickerProvider.notifier).setPointFromMap(point);
  }

  void _onPinDrag(LatLng point) {
    // Outside the lock the state keeps the last inside point.
    if (!_inside(point)) return;

    ref.read(locationPickerProvider.notifier).previewPoint(point);
  }

  void _onPinDragEnd(LatLng point) {
    if (!_inside(point)) {
      _refuse();
      setState(() => _pinRevision++);
      return;
    }

    ref.read(locationPickerProvider.notifier).setPointFromMap(point);
  }

  void _onResultTap(PlaceResult result) {
    if (!_inside(LatLng(result.latitude, result.longitude))) return _refuse();

    ref.read(locationPickerProvider.notifier).selectResult(result);
  }

  Set<Circle> _accuracyCircles(LatLng? point) {
    final meters = widget.accuracyMeters;

    if (point == null || meters == null || !meters.isFinite || meters <= 0) {
      return const {};
    }

    return {
      Circle(
        circleId: const CircleId('accuracy'),
        center: point,
        radius: math.min(meters, kMaxAccuracyRadiusMeters),
        fillColor: AppColors.brand.withValues(alpha: 0.12),
        strokeColor: AppColors.brand.withValues(alpha: 0.55),
        strokeWidth: 1,
      ),
    };
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _search() {
    ref.read(locationPickerProvider.notifier).search(_searchController.text);
  }

  @override
  Widget build(BuildContext context) {
    final picker = ref.watch(locationPickerProvider);

    // Fly to the point when a search result is chosen.
    ref.listen<int>(
      locationPickerProvider.select((s) => s.focusToken),
      (previous, next) {
        final point = ref.read(locationPickerProvider).point;
        if (point == null) return;
        _controller?.animateCamera(CameraUpdate.newLatLngZoom(point, 17));
      },
    );

    final restrict = widget.restrictToAngelesCity;

    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: LayoutBuilder(
        builder: (context, constraints) {
          // Lowest zoom at which the city box still fills the view, so
          // nothing outside Angeles City can be on screen (see
          // AngelesCityBounds). Only used when the lock is on.
          final minZoom = AngelesCityBounds.minZoomFor(
            Size(constraints.maxWidth, constraints.maxHeight),
          );

          final start = widget.initialPoint ?? kDefaultStationCenter;
          final startTarget =
              restrict ? AngelesCityBounds.keepInside(start) : start;
          final startZoom = widget.initialPoint != null ? 16.0 : 13.0;

          return Stack(
            children: [
              GoogleMap(
                initialCameraPosition: CameraPosition(
                  target: startTarget,
                  zoom: restrict ? math.max(startZoom, minZoom) : startZoom,
                ),
                cameraTargetBounds: restrict
                    ? CameraTargetBounds(AngelesCityBounds.bounds)
                    : CameraTargetBounds.unbounded,
                minMaxZoomPreference: restrict
                    ? MinMaxZoomPreference(minZoom, AngelesCityBounds.maxZoom)
                    : MinMaxZoomPreference.unbounded,
                mapType: _mapType,
                mapToolbarEnabled: false,
                myLocationButtonEnabled: false,
                zoomControlsEnabled: true,
                onMapCreated: (c) => _controller = c,
                onTap: _onMapTap,
                circles: _accuracyCircles(picker.point),
                markers: {
                  if (picker.point != null)
                    Marker(
                      markerId: MarkerId('station$_pinRevision'),
                      position: picker.point!,
                      draggable: true,
                      // Lat/Lng fields follow the pin while it is dragged...
                      onDrag: _onPinDrag,
                      // ...and the address is looked up once, on drop.
                      onDragEnd: _onPinDragEnd,
                    ),
                },
              ),

              // Search bar + results, over the top-left of the map.
              Positioned(
                top: 10,
                left: 10,
                width: 340,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Material(
                      elevation: 3,
                      borderRadius: BorderRadius.circular(8),
                      child: TextField(
                        controller: _searchController,
                        textInputAction: TextInputAction.search,
                        onSubmitted: (_) => _search(),
                        decoration: InputDecoration(
                          hintText: widget.searchHint,
                          filled: true,
                          fillColor: Colors.white,
                          isDense: true,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(8),
                            borderSide: BorderSide.none,
                          ),
                          prefixIcon: const Icon(Icons.search),
                          suffixIcon: picker.isSearching
                              ? const Padding(
                                  padding: EdgeInsets.all(12),
                                  child: SizedBox(
                                    width: 16,
                                    height: 16,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  ),
                                )
                              : IconButton(
                                  tooltip: 'Search',
                                  icon: const Icon(Icons.arrow_forward),
                                  onPressed: _search,
                                ),
                        ),
                      ),
                    ),
                    if (picker.results.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Material(
                        elevation: 3,
                        borderRadius: BorderRadius.circular(8),
                        color: Colors.white,
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxHeight: 280),
                          child: ListView.separated(
                            shrinkWrap: true,
                            padding: EdgeInsets.zero,
                            itemCount: picker.results.length,
                            separatorBuilder: (_, _) =>
                                const Divider(height: 1, color: AppColors.border),
                            itemBuilder: (context, i) {
                              final r = picker.results[i];

                              return ListTile(
                                dense: true,
                                leading: const Icon(
                                  Icons.place_outlined,
                                  size: 20,
                                  color: AppColors.brand,
                                ),
                                title: Text(
                                  r.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                subtitle: Text(
                                  r.displayName,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontSize: 11),
                                ),
                                onTap: () => _onResultTap(r),
                              );
                            },
                          ),
                        ),
                      ),
                    ],
                    if (picker.message != null) ...[
                      const SizedBox(height: 6),
                      _Note(text: picker.message!),
                    ],
                  ],
                ),
              ),

              // Layer switcher, top-right (clear of the zoom buttons below).
              Positioned(
                top: 10,
                right: 10,
                child: Material(
                  elevation: 3,
                  borderRadius: BorderRadius.circular(8),
                  color: Colors.white,
                  child: PopupMenuButton<MapType>(
                    tooltip: 'Map layer',
                    icon: const Icon(Icons.layers_outlined),
                    initialValue: _mapType,
                    onSelected: (t) => setState(() => _mapType = t),
                    itemBuilder: (_) => const [
                      PopupMenuItem(value: MapType.normal, child: Text('Roadmap')),
                      PopupMenuItem(
                        value: MapType.satellite,
                        child: Text('Satellite'),
                      ),
                      PopupMenuItem(
                        value: MapType.hybrid,
                        child: Text('Hybrid'),
                      ),
                      PopupMenuItem(value: MapType.terrain, child: Text('Terrain')),
                    ],
                  ),
                ),
              ),

              if (picker.isLookingUpAddress)
                const Positioned(
                  bottom: 10,
                  left: 10,
                  child: _Note(text: 'Looking up address...'),
                ),
            ],
          );
        },
      ),
    );
  }
}

class _Note extends StatelessWidget {
  final String text;

  const _Note({required this.text});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(8),
        boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 4)],
      ),
      child: Text(
        text,
        style: const TextStyle(fontSize: 12, color: AppColors.text1),
      ),
    );
  }
}
