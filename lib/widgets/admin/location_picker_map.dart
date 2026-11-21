import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

import '/providers/admin/emergency_service_provider.dart';
import '/utils/app_colors.dart';

/// Where the map opens when the service has no location yet.
const LatLng kDefaultStationCenter = LatLng(15.1450, 120.5887);

/// Map with a place-search bar floating over it. Selecting a result flies to
/// it and drops the marker; tapping the map or dragging the marker adjusts
/// the point. All state lives in [locationPickerProvider].
class LocationPickerMap extends ConsumerStatefulWidget {
  /// Existing location when editing, otherwise null.
  final LatLng? initialPoint;

  /// Placeholder of the search bar; each caller words it for what is being
  /// picked (a station, the scene of an incident...).
  final String searchHint;

  const LocationPickerMap({
    super.key,
    this.initialPoint,
    this.searchHint = 'Search a station name or address',
  });

  @override
  ConsumerState<LocationPickerMap> createState() => _LocationPickerMapState();
}

class _LocationPickerMapState extends ConsumerState<LocationPickerMap> {
  final _searchController = TextEditingController();
  GoogleMapController? _controller;
  MapType _mapType = MapType.normal;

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

    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: Stack(
        children: [
          GoogleMap(
            initialCameraPosition: CameraPosition(
              target: widget.initialPoint ?? kDefaultStationCenter,
              zoom: widget.initialPoint != null ? 16 : 13,
            ),
            mapType: _mapType,
            mapToolbarEnabled: false,
            myLocationButtonEnabled: false,
            zoomControlsEnabled: true,
            onMapCreated: (c) => _controller = c,
            onTap: (point) => ref
                .read(locationPickerProvider.notifier)
                .setPointFromMap(point),
            markers: {
              if (picker.point != null)
                Marker(
                  markerId: const MarkerId('station'),
                  position: picker.point!,
                  draggable: true,
                  // Lat/Lng fields follow the pin while it is dragged...
                  onDrag: (point) => ref
                      .read(locationPickerProvider.notifier)
                      .previewPoint(point),
                  // ...and the address is looked up once, on drop.
                  onDragEnd: (point) => ref
                      .read(locationPickerProvider.notifier)
                      .setPointFromMap(point),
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
                            onTap: () => ref
                                .read(locationPickerProvider.notifier)
                                .selectResult(r),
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
