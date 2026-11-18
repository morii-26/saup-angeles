import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

import '/enum/emergency_type.dart';
import '/models/admin/emergency_service_model.dart';
import '/models/report_model.dart';
import '/providers/admin/emergency_service_provider.dart';
import '/providers/admin/global_map_provider.dart';
import '/providers/admin/map_pin_provider.dart';
import '/providers/modal_guard_provider.dart';
import '/providers/admin/global_report_provider.dart';
import '/state/admin/global_map_state.dart';
import '/utils/angeles_city_bounds.dart';
import '/utils/app_colors.dart';
import '/utils/admin/date_format.dart';
import '/utils/admin/department_style.dart';
import '/utils/map_circles.dart';
import '/utils/map_pins/pin_style.dart';
import 'admin_report_detail_dialog.dart';
import 'department_chip.dart';
import 'report_chips.dart';

/// Every active incident from every department on one map. Pins are coloured
/// by department; tapping a pin (or a row in the list beside the map) opens
/// an info card over the map.
class GlobalIncidentMap extends ConsumerStatefulWidget {
  const GlobalIncidentMap({super.key});

  @override
  ConsumerState<GlobalIncidentMap> createState() => _GlobalIncidentMapState();
}

class _GlobalIncidentMapState extends ConsumerState<GlobalIncidentMap> {
  static const _focusZoom = 16.0;

  GoogleMapController? _controller;
  bool _didInitialFit = false;

  ReportModel? _find(List<ReportModel> reports, String? id) {
    if (id == null) return null;

    for (final r in reports) {
      if (r.reportID == id) return r;
    }

    return null;
  }

  EmergencyServiceModel? _findAgency(
    List<EmergencyServiceModel> agencies,
    String? id,
  ) {
    if (id == null) return null;

    for (final a in agencies) {
      if (a.id == id) return a;
    }

    return null;
  }

  /// Pin positions for the current mode. An agency saved without a location
  /// is listed in the table but has no pin.
  List<LatLng> _points() {
    if (ref.read(globalMapProvider).mode == GlobalMapMode.agencies) {
      return [
        for (final a in ref.read(globalMapAgenciesProvider))
          if (a.location != null)
            LatLng(a.location!.latitude, a.location!.longitude),
      ];
    }

    return [
      for (final r in ref.read(globalMapReportsProvider))
        LatLng(r.location.latitude, r.location.longitude),
    ];
  }

  Future<void> _focusSelected() async {
    final controller = _controller;

    if (controller == null) return;

    final s = ref.read(globalMapProvider);
    LatLng? target;

    if (s.mode == GlobalMapMode.agencies) {
      final p = _findAgency(
        ref.read(globalMapAgenciesProvider),
        s.selectedAgencyId,
      )?.location;

      if (p != null) target = LatLng(p.latitude, p.longitude);
    } else {
      final r = _find(ref.read(globalMapReportsProvider), s.selectedId);

      if (r != null) {
        target = LatLng(r.location.latitude, r.location.longitude);
      }
    }

    if (target == null) return;

    await controller.animateCamera(
      CameraUpdate.newLatLngZoom(target, _focusZoom),
    );
  }

  Future<void> _fitAll() async {
    final controller = _controller;
    final points = _points();

    if (controller == null || points.isEmpty) return;

    if (points.length == 1) {
      await controller.animateCamera(
        CameraUpdate.newLatLngZoom(points.first, 15),
      );
      return;
    }

    var minLat = 90.0, maxLat = -90.0, minLng = 180.0, maxLng = -180.0;

    for (final p in points) {
      minLat = min(minLat, p.latitude);
      maxLat = max(maxLat, p.latitude);
      minLng = min(minLng, p.longitude);
      maxLng = max(maxLng, p.longitude);
    }

    await controller.animateCamera(
      CameraUpdate.newLatLngBounds(
        LatLngBounds(
          southwest: LatLng(minLat, minLng),
          northeast: LatLng(maxLat, maxLng),
        ),
        72,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(globalMapProvider);
    final vm = ref.read(globalMapProvider.notifier);
    final isAgencies = s.mode == GlobalMapMode.agencies;

    // A dialog is open over the dashboard: the map behind it must not pan,
    // zoom, rotate or tilt (modal_guard_provider.dart).
    final modalOpen = ref.watch(isModalOpenProvider);

    // Only the current mode's list is drawn; the other one is left empty.
    final reports = isAgencies
        ? const <ReportModel>[]
        : ref.watch(globalMapReportsProvider);
    final agencies = isAgencies
        ? ref.watch(globalMapAgenciesProvider)
        : const <EmergencyServiceModel>[];

    final selected = _find(reports, s.selectedId);
    final selectedAgency = _findAgency(agencies, s.selectedAgencyId);
    final hasPins = isAgencies
        ? agencies.any((a) => a.location != null)
        : reports.isNotEmpty;

    // Custom pins; null until drawn, then the plain PinConfig pins are used.
    final incidentPins = ref.watch(adminIncidentPinSetProvider).value;
    final stationPins = ref.watch(stationPinSetProvider).value;
    final stations = s.showStations && !isAgencies
        ? (ref.watch(emergencyServicesProvider).value ?? const [])
        : const <EmergencyServiceModel>[];

    ref.listen<int>(
      globalMapProvider.select((x) => x.focusToken),
      (_, _) => _focusSelected(),
    );

    ref.listen<int>(
      globalMapProvider.select((x) => x.fitToken),
      (_, _) => _fitAll(),
    );

    // The stream usually delivers after the map exists: frame the pins once
    // when the first batch arrives.
    ref.listen<List<ReportModel>>(globalMapReportsProvider, (prev, next) {
      if (ref.read(globalMapProvider).mode != GlobalMapMode.reports) return;
      if (_didInitialFit || next.isEmpty || _controller == null) return;
      if (ref.read(globalMapProvider).selectedId != null) return;

      _didInitialFit = true;
      _fitAll();
    });

    // Same for agencies (they arrive on their own stream).
    ref.listen<List<EmergencyServiceModel>>(globalMapAgenciesProvider,
        (prev, next) {
      if (ref.read(globalMapProvider).mode != GlobalMapMode.agencies) return;
      if (_didInitialFit || _controller == null) return;
      if (!next.any((a) => a.location != null)) return;
      if (ref.read(globalMapProvider).selectedAgencyId != null) return;

      _didInitialFit = true;
      _fitAll();
    });

    // The lowest allowed zoom depends on how big the map is on screen, so it
    // is worked out from the layout (see AngelesCityBounds).
    return LayoutBuilder(
      builder: (context, constraints) {
        final minZoom = AngelesCityBounds.minZoomFor(
          Size(constraints.maxWidth, constraints.maxHeight),
        );

        return Stack(
      children: [
        GoogleMap(
          mapId: '516c7d237475ed0cf309690e',
          markerType: GoogleMapMarkerType.advancedMarker,

          // Starts on the city centre, never zoomed out past the lock.
          initialCameraPosition: CameraPosition(
            target: AngelesCityBounds.center,
            zoom: max(13.0, minZoom),
          ),

          // Angeles City lock, same as the dispatcher map: the camera cannot
          // pan outside the box, and cannot zoom out far enough to see
          // beyond it.
          cameraTargetBounds: CameraTargetBounds(AngelesCityBounds.bounds),
          minMaxZoomPreference: MinMaxZoomPreference(
            minZoom,
            AngelesCityBounds.maxZoom,
          ),
          mapType: s.mapType,

          // GPS accuracy of each incident pin (none in Agencies mode, where
          // `reports` is empty). Same builder as the dispatcher map.
          circles: buildAccuracyCircles(reports, selectedId: s.selectedId),
          markers: {
            // Stations first, so incident pins draw on top of them.
            for (final st in stations)
              if (st.location != null && s.departments.contains(st.type))
                AdvancedMarker(
                  markerId: MarkerId('station_${st.id}'),
                  position: LatLng(st.location!.latitude, st.location!.longitude),
                  anchor: kPinAnchor,
                  icon: stationPins?.pinFor(st.type, isActive: st.isActive) ??
                      PinConfig(
                        backgroundColor:
                            st.isActive ? st.type.color : kInactiveStationColor,
                        borderColor: Colors.white,
                      ),
                  infoWindow: InfoWindow(
                    title: st.name,
                    snippet: '${st.id}'
                        '${st.isActive ? '' : ' (inactive)'}'
                        '${st.contactNumber.isEmpty ? '' : ' | ${st.contactNumber}'}',
                  ),
                ),
            // Agencies mode: one pin per agency that has a saved location.
            for (final a in agencies)
              if (a.location != null)
                AdvancedMarker(
                  markerId: MarkerId('agency_${a.id}'),
                  position: LatLng(a.location!.latitude, a.location!.longitude),
                  anchor: kPinAnchor,
                  icon: stationPins?.pinFor(a.type, isActive: a.isActive) ??
                      PinConfig(
                        backgroundColor:
                            a.isActive ? a.type.color : kInactiveStationColor,
                        borderColor: a.id == s.selectedAgencyId
                            ? Colors.black
                            : Colors.white,
                      ),
                  infoWindow: InfoWindow(
                    title: a.name,
                    snippet: '${a.id}${a.isActive ? '' : ' (inactive)'}',
                  ),
                  onTap: () => vm.selectAgency(a.id, focus: false),
                ),
            for (final r in reports)
              AdvancedMarker(
                markerId: MarkerId('report_${r.reportID}'),
                position: LatLng(r.location.latitude, r.location.longitude),
                anchor: kPinAnchor,
                icon: incidentPins?.pinFor(
                      r.emergencyType,
                      r.priority,
                      selected: r.reportID == s.selectedId,
                    ) ??
                    PinConfig(
                      backgroundColor: r.emergencyType.color,
                      borderColor: r.reportID == s.selectedId
                          ? Colors.black
                          : Colors.white,
                    ),
                onTap: () => vm.select(r.reportID, focus: false),
              ),
          },
          mapToolbarEnabled: false,
          myLocationButtonEnabled: false,
          // Locked while any dialog is open.
          zoomGesturesEnabled: !modalOpen,
          scrollGesturesEnabled: !modalOpen,
          rotateGesturesEnabled: !modalOpen,
          tiltGesturesEnabled: !modalOpen,
          onTap: (_) => vm.clearSelection(),
          onMapCreated: (controller) {
            _controller = controller;

            // Arrived via "Show on map": the report was selected before this
            // map existed, so fly there instead of framing everything.
            if (s.selectedId != null || s.selectedAgencyId != null) {
              _focusSelected();
            } else if (hasPins) {
              _didInitialFit = true;
              _fitAll();
            }
          },
        ),

        // Layer switcher + fit-all, top right.
        Positioned(
          top: 10,
          right: 10,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _ControlBox(
                child: PopupMenuButton<MapType>(
                  tooltip: 'Map layers',
                  padding: EdgeInsets.zero,
                  position: PopupMenuPosition.under,
                  initialValue: s.mapType,
                  onSelected: vm.setMapType,
                  icon: const Icon(
                    Icons.layers_outlined,
                    size: 20,
                    color: AppColors.text1,
                  ),
                  itemBuilder: (_) => [
                    for (final (type, label, icon) in const [
                      (MapType.normal, 'Roadmap', Icons.map_outlined),
                      (
                        MapType.satellite,
                        'Satellite',
                        Icons.satellite_alt_outlined,
                      ),
                      (MapType.hybrid, 'Hybrid', Icons.layers_outlined),
                      (MapType.terrain, 'Terrain', Icons.terrain_outlined),
                    ])
                      PopupMenuItem<MapType>(
                        value: type,
                        child: Row(
                          children: [
                            Icon(
                              icon,
                              size: 18,
                              color: type == s.mapType
                                  ? AppColors.brand
                                  : AppColors.text2,
                            ),
                            const SizedBox(width: 10),
                            Expanded(child: Text(label)),
                            if (type == s.mapType)
                              const Icon(
                                Icons.check,
                                size: 16,
                                color: AppColors.brand,
                              ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              _ControlBox(
                child: IconButton(
                  tooltip: isAgencies ? 'Fit all agencies' : 'Fit all incidents',
                  padding: EdgeInsets.zero,
                  icon: const Icon(
                    Icons.zoom_out_map,
                    size: 20,
                    color: AppColors.text1,
                  ),
                  onPressed: vm.requestFit,
                ),
              ),
            ],
          ),
        ),

        // Legend, bottom right.
        Positioned(
          bottom: 24,
          right: 10,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(8),
              boxShadow: _shadow,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final t in EmergencyType.values)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 10,
                          height: 10,
                          decoration: BoxDecoration(
                            color: t.color,
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(t.label, style: const TextStyle(fontSize: 12)),
                      ],
                    ),
                  ),
                if (isAgencies)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 2),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SizedBox(
                          width: 10,
                          height: 10,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: kInactiveStationColor,
                              shape: BoxShape.circle,
                            ),
                          ),
                        ),
                        SizedBox(width: 8),
                        Text('Inactive', style: TextStyle(fontSize: 12)),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ),

        // Info card for the selected pin, bottom left.
        if (selected != null)
          Positioned(
            bottom: 24,
            left: 10,
            width: 340,
            child: _InfoCard(report: selected, onClose: vm.clearSelection),
          ),

        if (selectedAgency != null)
          Positioned(
            bottom: 24,
            left: 10,
            width: 340,
            child: _AgencyInfoCard(
              agency: selectedAgency,
              onClose: vm.clearSelection,
            ),
          ),

        if (!hasPins)
          Positioned(
            top: 12,
            left: 0,
            right: 64,
            child: Center(
              child: _Toast(
                !isAgencies
                    ? 'No incidents match the current layers.'
                    : agencies.isEmpty
                        ? 'No agencies match the current layers.'
                        : 'These agencies have no map location yet.',
              ),
            ),
          ),
      ],
    );
      },
    );
  }
}

const _shadow = [
  BoxShadow(color: Color(0x33000000), blurRadius: 6, offset: Offset(0, 2)),
];

class _ControlBox extends StatelessWidget {
  final Widget child;

  const _ControlBox({required this.child});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 40,
      height: 40,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(8),
        boxShadow: _shadow,
      ),
      child: child,
    );
  }
}

class _Toast extends StatelessWidget {
  final String text;

  const _Toast(this.text);

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(8),
        boxShadow: _shadow,
      ),
      child: Text(text, style: const TextStyle(fontSize: 12)),
    );
  }
}

class _InfoCard extends ConsumerWidget {
  final ReportModel report;
  final VoidCallback onClose;

  const _InfoCard({required this.report, required this.onClose});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final names = ref.watch(reporterNamesProvider);
    final reporter = report.lockedReporterName ?? names[report.userID] ?? '';

    return Material(
      elevation: 6,
      borderRadius: BorderRadius.circular(12),
      color: Colors.white,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                DepartmentChip(type: report.emergencyType),
                const Spacer(),
                SizedBox(
                  width: 28,
                  height: 28,
                  child: IconButton(
                    tooltip: 'Close',
                    padding: EdgeInsets.zero,
                    iconSize: 18,
                    onPressed: onClose,
                    icon: const Icon(Icons.close),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              report.referenceNumber.isEmpty
                  ? report.reportID
                  : report.referenceNumber,
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              children: [
                PriorityChip(priority: report.priority),
                StatusChip(status: report.status),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              report.description.isEmpty ? '(no description)' : report.description,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 12, height: 1.4),
            ),
            const SizedBox(height: 8),
            Text(
              [
                reporter.isEmpty ? 'Unknown reporter' : reporter,
                timeAgo(report.createdAt),
                if (report.locationAccuracy != null)
                  'GPS ${formatAccuracy(report.locationAccuracy!)}',
                if (report.assignedResponderName.isNotEmpty)
                  'Responder: ${report.assignedResponderName}',
                if (report.assignedAgencyLabel.isNotEmpty)
                  'Agency: ${report.assignedAgencyLabel}',
              ].join('  |  '),
              style: const TextStyle(fontSize: 11, color: AppColors.text2),
            ),
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton(
                onPressed: () =>
                    showAdminReportDetailDialog(context, report.reportID),
                child: const Text('View details'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AgencyInfoCard extends StatelessWidget {
  final EmergencyServiceModel agency;
  final VoidCallback onClose;

  const _AgencyInfoCard({required this.agency, required this.onClose});

  @override
  Widget build(BuildContext context) {
    final a = agency;

    return Material(
      elevation: 6,
      borderRadius: BorderRadius.circular(12),
      color: Colors.white,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                DepartmentChip(type: a.type),
                const SizedBox(width: 8),
                Text(
                  a.isActive ? 'Active' : 'Inactive',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: a.isActive ? Colors.green.shade700 : AppColors.text2,
                  ),
                ),
                const Spacer(),
                SizedBox(
                  width: 28,
                  height: 28,
                  child: IconButton(
                    tooltip: 'Close',
                    padding: EdgeInsets.zero,
                    iconSize: 18,
                    onPressed: onClose,
                    icon: const Icon(Icons.close),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              a.name.isEmpty ? a.id : a.name,
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 2),
            Text(
              a.id,
              style: const TextStyle(fontSize: 12, color: AppColors.text2),
            ),
            if (a.address.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                a.address,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 12, height: 1.4),
              ),
            ],
            if (a.contactNumber.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(
                a.contactNumber,
                style: const TextStyle(fontSize: 12, color: AppColors.text2),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
