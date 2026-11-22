import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

import '/enum/report_status.dart';
import '/models/report_model.dart';
import '/models/responder_location_model.dart';
import '/widgets/responder_eta_card.dart';
import '/providers/map_provider.dart';
import '/providers/admin/emergency_service_provider.dart';
import '/providers/modal_guard_provider.dart';
import '/providers/responder_location_provider.dart';
import '/state/map_state.dart';
import '/enum/emergency_type.dart';
import '/utils/angeles_city_bounds.dart';
import '/utils/app_colors.dart';
import '/utils/map_circles.dart';
import '/utils/initial_map_focus.dart';
import '/utils/map_fit.dart';
import '/providers/selected_incident_provider.dart';
import '/providers/admin/map_pin_provider.dart';
import '/providers/user_pin_icon_provider.dart';
import '/utils/map_pins/map_pin_sets.dart';
import '/state/selected_incident_state.dart';
import '/utils/user_pin_icon.dart';

class MapWidget extends ConsumerStatefulWidget {
  final List<ReportModel> reports;
  final void Function(ReportModel report)? onReportTap;

  /// Live Incidents only: selecting a DISPATCHED report with an assigned
  /// responder streams that responder's live position from the Realtime
  /// Database and draws it on the map. Tapping such a pin then selects it
  /// (instead of calling [onReportTap]) so the position can be followed.
  final bool trackResponders;

  /// Height of the inline map. Ignored in [isFullScreen] mode, where the map
  /// fills whatever space it is given. Defaults to 300.
  final double? height;

  /// True for the copy of the map shown by the Full Map dialog: it fills its
  /// parent, has square corners, and its overlay button reads "Exit Full Map".
  final bool isFullScreen;

  /// When given, a prominent "Full Map" button (or "Exit Full Map" when
  /// [isFullScreen]) is drawn on the map. The callback receives the camera
  /// the dispatcher is currently looking at (null until the map has moved),
  /// so the full-screen copy can open on the same view.
  final void Function(CameraPosition? camera)? onToggleFullScreen;

  /// Where the camera starts, instead of the station. Used by the Full Map
  /// dialog to carry over the inline map's view. When set, the map also skips
  /// flying to an already-selected incident on creation.
  final CameraPosition? initialCamera;

  /// How many dialogs are already open when this map is shown. The gestures
  /// lock while MORE than this are open. 0 for a map on the dashboard; 1 for
  /// the map inside the Full Map dialog, so it stays usable itself but locks
  /// when a report dialog opens over it.
  final int modalBaseline;

  /// Live Incidents maps: draws an "All Incidents" button that frames every
  /// pin in [reports] together with the station marker. Off for maps that
  /// show no incidents (the dashboard home card).
  final bool showAllIncidentsButton;

  /// One-time opening view. When given, the camera flies to
  /// [InitialMapFocus.target] (the highest-priority, latest live incident) the
  /// first time the reports have loaded, exactly once for this map instance.
  /// With no target it stays on its default view (the station, or the Angeles
  /// City centre when the station is unknown). Never repeated afterwards:
  /// later incidents, filter changes or panning do not move the camera. The
  /// buttons (All Incidents, Go to station, Go to pin) still do, on request.
  ///
  /// Ignored when [initialCamera] is set (Full Map carries the inline view
  /// over) or an incident was already selected (arriving from a notification's
  /// "Go to Live Incident").
  final InitialMapFocus? initialFocus;

  const MapWidget({
    super.key,
    this.reports = const [],
    this.onReportTap,
    this.trackResponders = false,
    this.height,
    this.isFullScreen = false,
    this.onToggleFullScreen,
    this.initialCamera,
    this.modalBaseline = 0,
    this.showAllIncidentsButton = false,
    this.initialFocus,
  });

  @override
  ConsumerState<MapWidget> createState() => _MapWidgetState();
}

class _MapWidgetState extends ConsumerState<MapWidget> {
  GoogleMapController? _controller;

  // The report whose incident + responder the camera was last fitted to, so
  // the camera frames both pins once per selection and then leaves the
  // dispatcher free to pan while the responder keeps moving.
  String? _fittedForReportId;

  // Last camera the dispatcher moved to (onCameraMove), handed to the Full
  // Map dialog so it opens on the same view.
  CameraPosition? _camera;

  // True while the camera is showing the "All Incidents + station" view. Set
  // by the button, cleared by any other programmatic camera move (go to
  // station, go to pin) so the button never claims a view that was replaced.
  bool _showingAll = false;

  // Initial focus is one-shot. Settled as soon as the first decision is made
  // (moved to an incident, or nothing to move to) or the dispatcher moves the
  // camera themselves with one of the buttons.
  bool _initialFocusSettled = false;

  // True only when the settle flew to an incident. Gates the station-driven
  // re-centre below, which would otherwise pull the camera away from it when
  // the station location arrives afterwards.
  bool _initialFocusApplied = false;

  /// BitmapDescriptor.hueAzure (210 degrees) as a colour, for the responder
  /// pin. Advanced markers take a PinConfig rather than a hue.
  static const _responderAzure = Color(0xFF007FFF);

  @override
  void didUpdateWidget(MapWidget oldWidget) {
    super.didUpdateWidget(oldWidget);

    if (widget.initialFocus == oldWidget.initialFocus) return;

    // Camera calls must not run while the widget tree is building.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _tryInitialFocus();
    });
  }

  /// Applies [MapWidget.initialFocus] once. Safe to call repeatedly (from
  /// onMapCreated and whenever the focus changes): it waits for the map and
  /// for loaded reports, acts at most once, then does nothing for good.
  void _tryInitialFocus() {
    if (_initialFocusSettled) return;

    final focus = widget.initialFocus;
    final controller = _controller;

    // Not opted in, or too early: wait for the map and for the first snapshot.
    if (focus == null || controller == null || !focus.ready) return;

    _initialFocusSettled = true;

    // Another source already chose the view, or the dispatcher already did.
    if (widget.initialCamera != null) return;
    if (ref.read(selectedIncidentProvider).reportId != null) return;

    final point = focus.point;

    // No live incident: stay on the default view (station / Angeles City).
    if (point == null) return;

    _initialFocusApplied = true;
    _setShowingAll(false);

    controller
        .animateCamera(CameraUpdate.newLatLngZoom(point, _focusZoom))
        .catchError((Object e) {
      debugPrint('[MAP] Could not focus the initial incident: $e');
    });
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(mapProvider);

    // A dialog is open over the dashboard: the map behind it must not pan,
    // zoom, rotate or tilt (modal_guard_provider.dart).
    final modalOpen = ref.watch(modalDepthProvider) > widget.modalBaseline;

    final userPinIcon = ref.watch(userPinIconProvider).value;
    final incidentPins = ref.watch(incidentPinSetProvider).value;
    final selectedId = ref.watch(
      selectedIncidentProvider.select((s) => s.reportId),
    );

    // The selected report, if it is dispatched to a responder. Watching the
    // responder's location only while this is non-null means the Realtime
    // Database listener lives exactly as long as the selection (the
    // provider is autoDispose).
    final trackedReport = widget.trackResponders ? _trackedReport(selectedId) : null;
    final responderAsync = trackedReport == null
        ? null
        : ref.watch(
            responderLocationProvider((
              reportID: trackedReport.reportID,
              responderID: trackedReport.assignedTo,
            )),
          );
    final responderLocation = responderAsync?.value;

    _syncResponderCamera(trackedReport, responderLocation);

    // GoogleMap's `initialCameraPosition` only seeds the camera once, at
    // creation — it isn't reactive. The station location resolves *after*
    // the map has already been created with the fallback position, so this
    // is what actually moves the camera once cameraPosition changes (e.g.
    // when the station's coordinates arrive from Firestore).
    ref.listen<MapState>(mapProvider, (previous, next) {
      if (previous?.cameraPosition == next.cameraPosition) return;

      // The station's coordinates often arrive after the incidents: do not
      // pull the camera off the incident the map just opened on.
      if (widget.initialFocus != null && _initialFocusApplied) return;

      _controller?.animateCamera(
        CameraUpdate.newCameraPosition(
          AngelesCityBounds.keepCameraInside(next.cameraPosition),
        ),
      );
    });

    // "Go to pin" in the incidents table: fly to the incident and open its
    // info window. The token changes on every request, so re-focusing the
    // same incident after panning away still moves the camera.
    ref.listen<SelectedIncidentState>(selectedIncidentProvider, (previous, next) {
      if (previous?.focusToken == next.focusToken) return;
      final lat = next.latitude;
      final lng = next.longitude;
      if (lat == null || lng == null) return;

      _focusOn(LatLng(lat, lng), next.reportId);
    });

    // Inline: a fixed height with the card's rounded bottom corners. Full
    // Map: no height of its own, so it takes the whole dialog.
    return ClipRRect(
      borderRadius: widget.isFullScreen
          ? BorderRadius.zero
          : const BorderRadius.only(
              bottomLeft: Radius.circular(12),
              bottomRight: Radius.circular(12),
            ),
      child: SizedBox(
        height: widget.isFullScreen ? null : (widget.height ?? 300),
        // The lowest allowed zoom depends on how big the map is on screen,
        // so it is worked out from the layout (see AngelesCityBounds).
        child: LayoutBuilder(
          builder: (context, constraints) {
            final minZoom = AngelesCityBounds.minZoomFor(
              Size(constraints.maxWidth, constraints.maxHeight),
            );

            return Stack(
          children: [
            GoogleMap(
              mapId: '516c7d237475ed0cf309690e',
              markerType: GoogleMapMarkerType.advancedMarker,

              // Starts inside the city even when the station location is
              // unknown (the Manila default is outside the lock).
              initialCameraPosition: AngelesCityBounds.keepCameraInside(
                widget.initialCamera ?? state.cameraPosition,
              ),

              // Angeles City lock: the camera cannot pan outside the box,
              // and cannot zoom out far enough to see beyond it.
              cameraTargetBounds:
                  CameraTargetBounds(AngelesCityBounds.bounds),
              minMaxZoomPreference: MinMaxZoomPreference(
                minZoom,
                AngelesCityBounds.maxZoom,
              ),

              // Driven by Riverpod: changing mapProvider's mapType restyles
              // the base map immediately.
              mapType: state.mapType,

              markers: _buildMarkers(
                state,
                selectedId,
                userPinIcon,
                incidentPins,
                trackedReport,
                responderLocation,
              ),

              // GPS accuracy of each report's pin: a translucent circle of
              // the reported radius (see buildAccuracyCircles).
              circles: buildAccuracyCircles(
                widget.reports,
                selectedId: selectedId,
              ),
              // Our own overlay buttons replace the built-in ones.
              mapToolbarEnabled: false,
              myLocationButtonEnabled: false,

              // Locked while any dialog is open.
              zoomGesturesEnabled: !modalOpen,
              scrollGesturesEnabled: !modalOpen,
              rotateGesturesEnabled: !modalOpen,
              tiltGesturesEnabled: !modalOpen,

              // Tapping empty map clears the highlighted incident.
              onTap: (_) =>
                  ref.read(selectedIncidentProvider.notifier).clear(),

              onMapCreated: (controller) {
                _controller = controller;

                // Arriving from a notification's "Go to Live Incident": the
                // incident was selected before this map existed, so the
                // listener above never saw it. Fly there now.
                // (Skipped when the caller gave an explicit starting view.)
                if (widget.initialCamera != null) return;

                final selected = ref.read(selectedIncidentProvider);
                final lat = selected.latitude;
                final lng = selected.longitude;
                if (lat != null && lng != null) {
                  // That selection is the opening view: no automatic focus.
                  _initialFocusSettled = true;
                  _focusOn(LatLng(lat, lng), selected.reportId);
                  return;
                }

                // Reports usually loaded already (tab switch): focus now.
                // Otherwise didUpdateWidget does it when the first snapshot
                // lands.
                _tryInitialFocus();
              },

              onCameraMove: (position) => _camera = position,

              onCameraIdle: () {
                debugPrint('Camera stopped.');
              },
            ),

            // Dispatched report selected: responder status, distance and ETA.
            if (trackedReport != null && responderAsync != null)
              Positioned(
                left: 10,
                bottom: 24, // clear of the Google logo
                right: 64, // keep clear of the control column on the right
                child: Align(
                  alignment: Alignment.bottomLeft,
                  child: ResponderEtaCard(
                    // Fresh state (and tick timer) for each followed report.
                    key: ValueKey(trackedReport.reportID),
                    report: trackedReport,
                    location: responderAsync,
                    onViewDetails: () => widget.onReportTap?.call(trackedReport),
                    onClose: () =>
                        ref.read(selectedIncidentProvider.notifier).clear(),
                  ),
                ),
              ),

            // Says whether the pin is the station's saved location or the
            // default location, and why — so a fallback is never mistaken for
            // the real station.
            Positioned(
              top: 10,
              // Clear of the Full Map button on the left, when there is one.
              left: widget.onToggleFullScreen != null ? 160 : 0,
              right: 64, // keep clear of the control column on the right
              child: Center(child: _LocationBanner(state: state)),
            ),

            // Left column: Full Map / Exit Full Map, then All Incidents.
            if (widget.onToggleFullScreen != null ||
                widget.showAllIncidentsButton)
              Positioned(
                top: 10,
                left: 10,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (widget.onToggleFullScreen != null)
                      _FullMapButton(
                        isFullScreen: widget.isFullScreen,
                        onPressed: () => widget.onToggleFullScreen!(_camera),
                      ),
                    if (widget.onToggleFullScreen != null &&
                        widget.showAllIncidentsButton)
                      const SizedBox(height: 8),
                    if (widget.showAllIncidentsButton)
                      _AllIncidentsButton(
                        active: _showingAll,
                        incidentCount: _incidentsInCity,
                        onPressed: _toggleAllIncidents,
                      ),
                  ],
                ),
              ),

            // Floating controls: layer selector + go-to-station.
            Positioned(
              top: 10,
              right: 10,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _MapLayerSelector(
                    selected: state.mapType,
                    onSelected: (type) =>
                        ref.read(mapProvider.notifier).setMapType(type),
                  ),
                  const SizedBox(height: 8),
                  _MapControlButton(
                    tooltip: state.locationStatus == LocationStatus.fallback
                        ? 'Reload station location'
                        : 'Go to my station',
                    icon: Icons.home_work_outlined,
                    onPressed: _goToStation,
                  ),
                ],
              ),
            ),
          ],
            );
          },
        ),
      ),
    );
  }

  static const _focusZoom = 16.0;

  /// Incident pins inside the Angeles City box: what the "All Incidents"
  /// view can actually frame.
  int get _incidentsInCity => widget.reports
      .where(
        (r) => AngelesCityBounds.contains(
          LatLng(r.location.latitude, r.location.longitude),
        ),
      )
      .length;

  void _setShowingAll(bool value) {
    if (_showingAll == value || !mounted) return;
    setState(() => _showingAll = value);
  }

  /// "All Incidents" button. First press: clear the highlighted incident and
  /// frame every incident together with the station marker. Second press:
  /// back to the station view.
  Future<void> _toggleAllIncidents() async {
    final controller = _controller;

    if (controller == null) return;

    _initialFocusSettled = true; // an explicit camera choice wins

    if (_showingAll) {
      await _goToStation();
      return;
    }

    final state = ref.read(mapProvider);

    // The Manila fallback is not a station: leave it out of the framing.
    final fit = computeAllIncidentsFit(
      incidents: [
        for (final r in widget.reports)
          LatLng(r.location.latitude, r.location.longitude),
      ],
      station: state.locationStatus == LocationStatus.station
          ? state.stationPosition
          : null,
    );

    ref.read(selectedIncidentProvider.notifier).clear();
    _setShowingAll(true);

    try {
      if (fit == null) {
        // No incident and no known station inside the city: show the city.
        await controller.animateCamera(
          CameraUpdate.newLatLngBounds(AngelesCityBounds.bounds, 24),
        );
      } else if (fit.point != null) {
        await controller.animateCamera(
          CameraUpdate.newLatLngZoom(fit.point!, _focusZoom),
        );
      } else {
        await controller.animateCamera(
          CameraUpdate.newLatLngBounds(fit.bounds!, 70),
        );
      }
    } catch (e) {
      debugPrint('[MAP] Could not frame all incidents: $e');
    }
  }

  /// Dispatched and handed to a responder: the only reports whose responder
  /// position is shown.
  static bool _isTrackable(ReportModel report) =>
      report.status == ReportStatus.dispatched && report.assignedTo.isNotEmpty;

  ReportModel? _trackedReport(String? selectedId) {
    if (selectedId == null) return null;

    for (final report in widget.reports) {
      if (report.reportID == selectedId) {
        return _isTrackable(report) ? report : null;
      }
    }

    return null;
  }

  /// Frames the incident and its responder together the first time the
  /// responder's position arrives for a selection ("Go to pin" zooms to the
  /// incident alone, which could leave a responder several km away off-screen).
  void _syncResponderCamera(
    ReportModel? tracked,
    ResponderLocationModel? responder,
  ) {
    if (tracked == null) {
      _fittedForReportId = null;
      return;
    }

    if (responder == null || _fittedForReportId == tracked.reportID) return;

    _fittedForReportId = tracked.reportID;

    final incident = LatLng(tracked.location.latitude, tracked.location.longitude);
    final position = LatLng(responder.latitude, responder.longitude);

    // Camera calls must not run while the widget tree is building.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _showBoth(incident, position);
    });
  }

  Future<void> _showBoth(LatLng incident, LatLng responder) async {
    final controller = _controller;

    if (controller == null) return;

    try {
      final veryClose =
          (incident.latitude - responder.latitude).abs() < 0.0005 &&
              (incident.longitude - responder.longitude).abs() < 0.0005;

      if (veryClose) {
        await controller.animateCamera(
          CameraUpdate.newLatLngZoom(incident, 17),
        );
        return;
      }

      final bounds = LatLngBounds(
        southwest: LatLng(
          math.min(incident.latitude, responder.latitude),
          math.min(incident.longitude, responder.longitude),
        ),
        northeast: LatLng(
          math.max(incident.latitude, responder.latitude),
          math.max(incident.longitude, responder.longitude),
        ),
      );

      await controller.animateCamera(CameraUpdate.newLatLngBounds(bounds, 70));
    } catch (e) {
      debugPrint('[MAP] Could not frame the responder: $e');
    }
  }

  /// Animates the camera to the station pin at street level. If the station
  /// has no usable coordinates (default location shown), re-read the
  /// `emergencyServices` stream instead; the camera moves on its own when
  /// real coordinates arrive (see ref.listen above).
  Future<void> _goToStation() async {
    _initialFocusSettled = true; // an explicit camera choice wins
    _initialFocusApplied = false; // and the station re-centre may run again

    final state = ref.read(mapProvider);

    if (state.locationStatus == LocationStatus.fallback) {
      ref.invalidate(emergencyServicesProvider);
      return;
    }

    _setShowingAll(false);
    ref.read(selectedIncidentProvider.notifier).clear();
    await _controller?.animateCamera(
      CameraUpdate.newLatLngZoom(state.stationPosition, _focusZoom),
    );
  }

  Future<void> _focusOn(LatLng target, String? reportId) async {
    final controller = _controller;
    if (controller == null) return;

    _initialFocusSettled = true; // an explicit camera choice wins
    _setShowingAll(false);

    await controller.animateCamera(
      CameraUpdate.newLatLngZoom(target, _focusZoom),
    );

    if (!mounted || reportId == null) return;

    // Best effort: not every platform/marker type supports programmatic
    // info windows, and the highlighted pin is the main signal anyway.
    try {
      await controller.showMarkerInfoWindow(MarkerId('report_$reportId'));
    } catch (e) {
      debugPrint('[MAP] Could not open info window: $e');
    }
  }

  Set<AdvancedMarker> _buildMarkers(
    MapState state,
    String? selectedId,
    BitmapDescriptor? userPinIcon,
    IncidentPinSet? incidentPins,
    ReportModel? trackedReport,
    ResponderLocationModel? responderLocation,
  ) {
    final markers = <AdvancedMarker>{_buildUserMarker(state, userPinIcon)};

    for (final report in widget.reports) {
      markers.add(
        AdvancedMarker(
          markerId: MarkerId('report_${report.reportID}'),
          position: LatLng(report.currentLocation.latitude, report.currentLocation.longitude),
          // Custom pin (department colour + glyph + priority dot). Until
          // the pin set has finished drawing, fall back to the plain pin.
          icon: incidentPins?.pinFor(
                report.emergencyType,
                report.priority,
                selected: report.reportID == selectedId,
              ) ??
              _reportPinConfig(
                report,
                selected: report.reportID == selectedId,
              ),
          infoWindow: InfoWindow(
            title: report.referenceNumber,
            snippet:
                '${report.emergencyType.name} • '
                '${report.status.name}'
                '${report.locationAccuracy == null ? '' : ' • ${formatAccuracy(report.locationAccuracy!)}'}',
          ),
          onTap: () {
            // A dispatched report is selected (so its responder is followed
            // on the map) instead of opening the modal detail dialog.
            if (widget.trackResponders && _isTrackable(report)) {
              ref.read(selectedIncidentProvider.notifier).select(report);
              return;
            }

            widget.onReportTap?.call(report);
          },
        ),
      );
    }

    if (trackedReport != null && responderLocation != null) {
      markers.add(_buildResponderMarker(trackedReport, responderLocation));
    }

    return markers;
  }

  /// The assigned responder's live position: an azure pin that moves as the
  /// Realtime Database node updates.
  AdvancedMarker _buildResponderMarker(
    ReportModel report,
    ResponderLocationModel location,
  ) {
    final name = report.assignedResponderName.trim();

    return AdvancedMarker(
      markerId: const MarkerId('responder'),
      position: LatLng(location.latitude, location.longitude),
      icon: PinConfig(
        backgroundColor: _responderAzure,
        borderColor: Colors.white,
      ),
      infoWindow: InfoWindow(
        title: name.isEmpty ? 'Responder' : name,
        snippet: 'En route to ${report.referenceNumber}',
      ),
    );
  }

  /// The dispatcher's station pin: larger than the incident pins, violet.
  /// Falls back to a plain violet PinConfig until the custom bitmap has been
  /// drawn.
  AdvancedMarker _buildUserMarker(MapState state, BitmapDescriptor? icon) {
    final String snippet;
    switch (state.locationStatus) {
      case LocationStatus.locating:
        snippet = 'Loading station location…';
      case LocationStatus.station:
        snippet = 'Station location';
      case LocationStatus.fallback:
        snippet = 'Default location (Manila) — '
            '${state.locationMessage ?? 'station location unavailable'}';
    }

    final name = state.stationName.trim();

    return AdvancedMarker(
      markerId: const MarkerId('current_location'),
      position: state.stationPosition,
      icon: icon ??
          PinConfig(
            backgroundColor: kUserPinColor,
            borderColor: Colors.white,
          ),
      infoWindow: InfoWindow(
        title: name.isEmpty ? 'Your station' : name,
        snippet: snippet,
      ),
    );
  }

  PinConfig _reportPinConfig(ReportModel report, {bool selected = false}) {
    switch (report.emergencyType) {
      case EmergencyType.medical:
        return PinConfig(
          backgroundColor: Colors.red,
          borderColor: selected ? Colors.black : Colors.white,
        );

      case EmergencyType.fire:
        return PinConfig(
          backgroundColor: Colors.orange,
          borderColor: selected ? Colors.black : Colors.white,
        );

      case EmergencyType.police:
        return PinConfig(
          backgroundColor: const Color.fromARGB(255, 39, 98, 176),
          borderColor: selected ? Colors.black : Colors.white,
        );
    }
  }
}

// ─── Location status banner ────────────────────────────────────────────────

class _LocationBanner extends StatelessWidget {
  final MapState state;

  const _LocationBanner({required this.state});

  @override
  Widget build(BuildContext context) {
    final Color color;
    final String text;

    final name = state.stationName.trim();

    switch (state.locationStatus) {
      case LocationStatus.locating:
        color = AppColors.text2;
        text = 'Loading station location…';
      case LocationStatus.station:
        color = Colors.green.shade700;
        text = name.isEmpty ? 'Station location' : 'Station: $name';
      case LocationStatus.fallback:
        color = AppColors.priorityHigh;
        text = 'Default location (Manila). '
            '${state.locationMessage ?? 'Station location unavailable.'}';
    }

    final locating = state.locationStatus == LocationStatus.locating;

    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 440),
      child: Tooltip(
        message: text,
        child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: AppColors.border),
          boxShadow: const [
            BoxShadow(
              color: Color(0x1F000000),
              blurRadius: 6,
              offset: Offset(0, 2),
            ),
          ],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (locating)
              const SizedBox(
                width: 12,
                height: 12,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            else
              Icon(
                state.locationStatus == LocationStatus.fallback
                    ? Icons.location_off_outlined
                    : Icons.home_work_outlined,
                size: 14,
                color: color,
              ),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                text,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                  color: color,
                ),
              ),
            ),
          ],
        ),
      ),
      ),
    );
  }
}

// ─── Floating map controls ─────────────────────────────────────────────────

/// Labelled pill that opens (or closes) the full-screen map. Bigger and
/// wordier than the square icon buttons on purpose: it is the main way out of
/// the tab layout.
class _FullMapButton extends StatelessWidget {
  final bool isFullScreen;
  final VoidCallback onPressed;

  const _FullMapButton({required this.isFullScreen, required this.onPressed});

  @override
  Widget build(BuildContext context) {
    final label = isFullScreen ? 'Exit Full Map' : 'Full Map';

    return Tooltip(
      message: isFullScreen ? 'Return to the Live Incidents tab' : 'Open the map full screen',
      child: Container(
        decoration: BoxDecoration(
          color: AppColors.brand,
          borderRadius: BorderRadius.circular(8),
          boxShadow: _kControlShadow,
        ),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: onPressed,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    isFullScreen ? Icons.fullscreen_exit : Icons.fullscreen,
                    size: 20,
                    color: Colors.white,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    label,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: Colors.white,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Pill toggle that frames every incident together with the station marker.
/// Highlighted (brand colour) while that view is showing; the count is the
/// number of incident pins inside Angeles City.
class _AllIncidentsButton extends StatelessWidget {
  final bool active;
  final int incidentCount;
  final VoidCallback onPressed;

  const _AllIncidentsButton({
    required this.active,
    required this.incidentCount,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    final foreground = active ? Colors.white : AppColors.text1;

    return Tooltip(
      message: active
          ? 'Back to my station'
          : 'Show all incidents and my station',
      child: Container(
        decoration: BoxDecoration(
          color: active ? AppColors.brand : Colors.white,
          borderRadius: BorderRadius.circular(8),
          border: active ? null : Border.all(color: AppColors.border),
          boxShadow: _kControlShadow,
        ),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: onPressed,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.zoom_out_map, size: 18, color: foreground),
                  const SizedBox(width: 6),
                  Text(
                    'All Incidents ($incidentCount)',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: foreground,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

const _kControlShadow = [
  BoxShadow(color: Color(0x33000000), blurRadius: 6, offset: Offset(0, 2)),
];

/// Square white button used by the map overlay controls.
class _MapControlButton extends StatelessWidget {
  final String tooltip;
  final IconData icon;
  final VoidCallback onPressed;

  const _MapControlButton({
    required this.tooltip,
    required this.icon,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Container(
        width: 40,
        height: 40,
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(8),
          boxShadow: _kControlShadow,
        ),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: onPressed,
            child: Icon(icon, size: 20, color: kUserPinColor),
          ),
        ),
      ),
    );
  }
}

/// Layer picker: a floating button that opens a menu of base-map styles.
class _MapLayerSelector extends StatelessWidget {
  final MapType selected;
  final ValueChanged<MapType> onSelected;

  const _MapLayerSelector({required this.selected, required this.onSelected});

  static const _options = <(MapType, String, IconData)>[
    (MapType.normal, 'Roadmap', Icons.map_outlined),
    (MapType.satellite, 'Satellite', Icons.satellite_alt_outlined),
    (MapType.hybrid, 'Hybrid', Icons.layers_outlined),
    (MapType.terrain, 'Terrain', Icons.terrain_outlined),
  ];

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 40,
      height: 40,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(8),
        boxShadow: _kControlShadow,
      ),
      child: PopupMenuButton<MapType>(
        tooltip: 'Map layers',
        padding: EdgeInsets.zero,
        position: PopupMenuPosition.under,
        offset: const Offset(0, 6),
        initialValue: selected,
        onSelected: onSelected,
        icon: const Icon(Icons.layers_outlined, size: 20, color: AppColors.text1),
        itemBuilder: (_) => [
          for (final (type, label, icon) in _options)
            PopupMenuItem<MapType>(
              value: type,
              child: Row(
                children: [
                  Icon(
                    icon,
                    size: 18,
                    color: type == selected ? AppColors.brand : AppColors.text2,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      label,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight:
                            type == selected ? FontWeight.w600 : FontWeight.w400,
                      ),
                    ),
                  ),
                  if (type == selected)
                    const Icon(Icons.check, size: 16, color: AppColors.brand),
                ],
              ),
            ),
        ],
      ),
    );
  }
}