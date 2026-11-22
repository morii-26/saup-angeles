import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

import '/models/report_model.dart';
import '/providers/admin/map_pin_provider.dart';
import '/utils/angeles_city_bounds.dart';
import '/utils/app_colors.dart';
import '/utils/map_circles.dart';
import '/utils/map_pins/pin_style.dart';
import '/utils/map_pins/responder_pin_icon.dart';

/// Map framed to show the incident and its responder together.
///
/// Two pins that cannot be confused:
///  - the REPORT is the app's incident teardrop (department colour, glyph and
///    priority dot, the same pin as the Live Incidents map), with its GPS
///    accuracy circle;
///  - the RESPONDER is a round teal unit badge (see buildResponderPinIcon).
/// A small legend on the map names both.
///
/// Locked to Angeles City like the other dispatcher maps.
///
/// The camera is fitted to both points when the map is created and again
/// whenever the "Fit both" button is pressed, but NOT on every position
/// update, so a dispatcher who pans or zooms is never snapped back while the
/// responder keeps moving. The responder pin itself follows each update.
///
/// [isFullScreen] is the copy shown by the full-screen view: it fills its
/// parent and has square corners. [onToggleFullScreen] draws the expand /
/// collapse button and receives the camera the dispatcher is looking at, so
/// the other copy can open on the same view.
class ResponderTrackingMap extends ConsumerStatefulWidget {
  final ReportModel report;
  final LatLng responder;
  final String responderLabel;

  /// Height of the inline map. Ignored when [isFullScreen].
  final double height;

  final bool isFullScreen;
  final void Function(CameraPosition? camera)? onToggleFullScreen;

  /// Where the camera starts instead of framing both pins. When set, the map
  /// also skips the automatic fit on creation.
  final CameraPosition? initialCamera;

  /// Short heading drawn at the top centre (used full screen, where the
  /// dialog's own title is not visible).
  final String? title;

  /// Drawn at the bottom left (the ETA card in full screen).
  final Widget? overlay;

  const ResponderTrackingMap({
    super.key,
    required this.report,
    required this.responder,
    this.responderLabel = 'Responder',
    this.height = 280,
    this.isFullScreen = false,
    this.onToggleFullScreen,
    this.initialCamera,
    this.title,
    this.overlay,
  });

  @override
  ConsumerState<ResponderTrackingMap> createState() =>
      _ResponderTrackingMapState();
}

class _ResponderTrackingMapState extends ConsumerState<ResponderTrackingMap> {
  // Same map ID as MapWidget (Advanced Markers need one).
  static const _mapId = '516c7d237475ed0cf309690e';

  // Default marker anchor (bottom centre), used by the plain fallback pins.
  static const _defaultAnchor = Offset(0.5, 1.0);

  GoogleMapController? _controller;

  // Last camera the dispatcher moved to, handed to the other copy of the map
  // when the full-screen view is opened or closed.
  CameraPosition? _camera;

  LatLng get _incident => LatLng(
        widget.report.currentLocation.latitude,
        widget.report.currentLocation.longitude,
      );

  @override
  Widget build(BuildContext context) {
    final report = widget.report;
    final a = _incident;
    final b = widget.responder;
    final full = widget.isFullScreen;

    final incidentIcon = ref
        .watch(incidentPinSetProvider)
        .value
        ?.pinFor(report.emergencyType, report.priority);
    final responderIcon = ref.watch(responderPinIconProvider).value;

    final accuracy = report.locationAccuracy;
    final hasToggle = widget.onToggleFullScreen != null;

    return SizedBox(
      height: full ? null : widget.height,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(full ? 0 : 12),
        // The lowest allowed zoom depends on how big the map is on screen
        // (inline vs full screen), so it is worked out from the layout.
        child: LayoutBuilder(
          builder: (context, constraints) {
            final minZoom = AngelesCityBounds.minZoomFor(
              Size(constraints.maxWidth, constraints.maxHeight),
            );

            return Stack(
              children: [
                GoogleMap(
                  mapId: _mapId,
                  markerType: GoogleMapMarkerType.advancedMarker,
                  // Only a seed: _fit() frames both pins right after
                  // creation (unless a starting camera was handed over).
                  initialCameraPosition: AngelesCityBounds.keepCameraInside(
                    widget.initialCamera ??
                        CameraPosition(
                          target: LatLng(
                            (a.latitude + b.latitude) / 2,
                            (a.longitude + b.longitude) / 2,
                          ),
                          zoom: 14,
                        ),
                  ),

                  // Angeles City lock, same as the dispatcher's other maps.
                  cameraTargetBounds:
                      CameraTargetBounds(AngelesCityBounds.bounds),
                  minMaxZoomPreference: MinMaxZoomPreference(
                    minZoom,
                    AngelesCityBounds.maxZoom,
                  ),

                  // GPS accuracy of the report's pin (nothing is drawn when
                  // the report has no locationAccuracy).
                  circles: buildAccuracyCircles(
                    [report],
                    selectedId: report.reportID,
                  ),

                  markers: <AdvancedMarker>{
                    AdvancedMarker(
                      markerId: const MarkerId('incident'),
                      position: a,
                      // The teardrop's tip, not the bottom of the image,
                      // sits on the coordinate.
                      anchor:
                          incidentIcon != null ? kPinAnchor : _defaultAnchor,
                      icon: incidentIcon ??
                          PinConfig(
                            backgroundColor:
                                dispatcherIncidentColor(report.emergencyType),
                            borderColor: Colors.white,
                          ),
                      infoWindow: InfoWindow(
                        title: report.referenceNumber,
                        snippet: 'Incident location'
                            '${accuracy == null ? '' : ' • ${formatAccuracy(accuracy)}'}',
                      ),
                    ),
                    AdvancedMarker(
                      markerId: const MarkerId('responder'),
                      position: b,
                      // The badge is round: anchored on its centre.
                      anchor: responderIcon != null
                          ? kResponderPinAnchor
                          : _defaultAnchor,
                      icon: responderIcon ??
                          PinConfig(
                            backgroundColor: kResponderPinColor,
                            borderColor: Colors.white,
                          ),
                      infoWindow: InfoWindow(
                        title: widget.responderLabel,
                        snippet: 'Live responder location',
                      ),
                    ),
                  },
                  mapToolbarEnabled: false,
                  myLocationButtonEnabled: false,
                  zoomGesturesEnabled: true,
                  scrollGesturesEnabled: true,
                  onCameraMove: (position) => _camera = position,
                  onMapCreated: (controller) {
                    _controller = controller;

                    // A starting view was handed over (the other copy of
                    // this map): keep it instead of re-framing.
                    if (widget.initialCamera != null) return;

                    // Camera calls must not run while the tree is still
                    // being built/laid out (the dialog is animating in).
                    WidgetsBinding.instance.addPostFrameCallback((_) {
                      if (mounted) _fit();
                    });
                  },
                ),

                // Expand / collapse.
                if (hasToggle)
                  Positioned(
                    top: 10,
                    left: 10,
                    child: _ExpandButton(
                      isFullScreen: full,
                      onPressed: () => widget.onToggleFullScreen!(_camera),
                    ),
                  ),

                // Which pin is which.
                Positioned(
                  top: hasToggle ? 58 : 10,
                  left: 10,
                  child: _PinLegend(
                    incidentColor: dispatcherIncidentColor(report.emergencyType),
                  ),
                ),

                if (widget.title != null)
                  Positioned(
                    top: 10,
                    left: hasToggle ? 170 : 10,
                    right: 64,
                    child: Center(child: _TitleChip(text: widget.title!)),
                  ),

                // Fit both pins.
                Positioned(
                  top: 10,
                  right: 10,
                  child: Material(
                    color: Colors.white,
                    elevation: 2,
                    shape: const CircleBorder(),
                    child: IconButton(
                      tooltip: 'Fit incident and responder',
                      visualDensity: VisualDensity.compact,
                      iconSize: 18,
                      color: AppColors.text1,
                      icon: const Icon(Icons.center_focus_strong_outlined),
                      onPressed: _fit,
                    ),
                  ),
                ),

                if (widget.overlay != null)
                  Positioned(
                    left: 12,
                    bottom: 28, // clear of the Google logo
                    child: widget.overlay!,
                  ),
              ],
            );
          },
        ),
      ),
    );
  }

  /// Frames the incident and the responder together.
  Future<void> _fit() async {
    final controller = _controller;
    if (controller == null) return;

    final a = _incident;
    final b = widget.responder;

    try {
      // A bounds update on two (almost) identical points zooms to the
      // maximum level; frame the incident at street level instead.
      final veryClose = (a.latitude - b.latitude).abs() < 0.0005 &&
          (a.longitude - b.longitude).abs() < 0.0005;

      if (veryClose) {
        await controller.animateCamera(CameraUpdate.newLatLngZoom(a, 17));
        return;
      }

      final bounds = LatLngBounds(
        southwest: LatLng(
          math.min(a.latitude, b.latitude),
          math.min(a.longitude, b.longitude),
        ),
        northeast: LatLng(
          math.max(a.latitude, b.latitude),
          math.max(a.longitude, b.longitude),
        ),
      );

      await controller.animateCamera(
        CameraUpdate.newLatLngBounds(bounds, widget.isFullScreen ? 110 : 60),
      );
    } catch (e) {
      debugPrint('[MAP] Could not frame incident and responder: $e');
    }
  }
}

// ─── Overlay widgets ───────────────────────────────────────────────────────

const _kControlShadow = [
  BoxShadow(color: Color(0x33000000), blurRadius: 6, offset: Offset(0, 2)),
];

/// Labelled pill that expands the map to full screen (or collapses it).
class _ExpandButton extends StatelessWidget {
  final bool isFullScreen;
  final VoidCallback onPressed;

  const _ExpandButton({required this.isFullScreen, required this.onPressed});

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: isFullScreen
          ? 'Back to the Track Responder window'
          : 'Open the live map full screen',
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
                    isFullScreen ? 'Exit Full Screen' : 'Full Screen',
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

class _TitleChip extends StatelessWidget {
  final String text;

  const _TitleChip({required this.text});

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 440),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: AppColors.border),
          boxShadow: _kControlShadow,
        ),
        child: Text(
          text,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: AppColors.text1,
          ),
        ),
      ),
    );
  }
}

/// "Responder" (round badge) and "Incident" (teardrop) keys, drawn to match
/// the pins on the map.
class _PinLegend extends StatelessWidget {
  final Color incidentColor;

  const _PinLegend({required this.incidentColor});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AppColors.border),
        boxShadow: _kControlShadow,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _LegendRow(
            swatch: Container(
              width: 20,
              height: 20,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: Colors.white,
                shape: BoxShape.circle,
                border: Border.all(color: kResponderPinColor, width: 3),
              ),
              child: const Icon(
                Icons.support_agent,
                size: 11,
                color: kResponderPinColor,
              ),
            ),
            label: 'Responder',
          ),
          const SizedBox(height: 6),
          _LegendRow(
            swatch: Icon(Icons.location_on, size: 20, color: incidentColor),
            label: 'Incident',
          ),
        ],
      ),
    );
  }
}

class _LegendRow extends StatelessWidget {
  final Widget swatch;
  final String label;

  const _LegendRow({required this.swatch, required this.label});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(width: 20, height: 20, child: Center(child: swatch)),
        const SizedBox(width: 8),
        Text(
          label,
          style: const TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: AppColors.text1,
          ),
        ),
      ],
    );
  }
}
