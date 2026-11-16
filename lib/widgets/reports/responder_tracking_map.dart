import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

import '/utils/app_colors.dart';

/// Small map framed to show the incident and its responder together:
/// a red pin for the incident and an azure pin for the responder.
///
/// The camera is fitted to both points when the map is created and again
/// whenever the "Fit both" button is pressed, but NOT on every position
/// update, so a dispatcher who pans or zooms is never snapped back while the
/// responder keeps moving. The responder pin itself follows each update.
///
/// Uses the same advanced-marker setup as MapWidget (the map ID is required
/// for AdvancedMarker), so the pins are PinConfig colours rather than
/// BitmapDescriptor.defaultMarkerWithHue: red = hueRed, azure = hueAzure.
class ResponderTrackingMap extends StatefulWidget {
  final LatLng incident;
  final LatLng responder;
  final String incidentLabel;
  final String responderLabel;
  final double height;

  const ResponderTrackingMap({
    super.key,
    required this.incident,
    required this.responder,
    this.incidentLabel = 'Incident',
    this.responderLabel = 'Responder',
    this.height = 280,
  });

  @override
  State<ResponderTrackingMap> createState() => _ResponderTrackingMapState();
}

class _ResponderTrackingMapState extends State<ResponderTrackingMap> {
  // Same map ID as MapWidget (Advanced Markers need one).
  static const _mapId = '516c7d237475ed0cf309690e';

  // hueRed / hueAzure (210 degrees), as colours for PinConfig.
  static const _incidentRed = Color(0xFFFF0000);
  static const _responderAzure = Color(0xFF007FFF);

  GoogleMapController? _controller;

  @override
  Widget build(BuildContext context) {
    final a = widget.incident;
    final b = widget.responder;

    return SizedBox(
      height: widget.height,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: Stack(
          children: [
            GoogleMap(
              mapId: _mapId,
              markerType: GoogleMapMarkerType.advancedMarker,
              // Only a seed: _fit() frames both pins right after creation.
              initialCameraPosition: CameraPosition(
                target: LatLng(
                  (a.latitude + b.latitude) / 2,
                  (a.longitude + b.longitude) / 2,
                ),
                zoom: 14,
              ),
              markers: <AdvancedMarker>{
                AdvancedMarker(
                  markerId: const MarkerId('incident'),
                  position: a,
                  icon: PinConfig(
                    backgroundColor: _incidentRed,
                    borderColor: Colors.white,
                  ),
                  infoWindow: InfoWindow(
                    title: widget.incidentLabel,
                    snippet: 'Incident location',
                  ),
                ),
                AdvancedMarker(
                  markerId: const MarkerId('responder'),
                  position: b,
                  icon: PinConfig(
                    backgroundColor: _responderAzure,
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
              onMapCreated: (controller) {
                _controller = controller;

                // Camera calls must not run while the tree is still being
                // built/laid out (the dialog is animating in).
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (mounted) _fit();
                });
              },
            ),
            Positioned(
              top: 8,
              right: 8,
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
          ],
        ),
      ),
    );
  }

  /// Frames the incident and the responder together.
  Future<void> _fit() async {
    final controller = _controller;
    if (controller == null) return;

    final a = widget.incident;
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

      await controller.animateCamera(CameraUpdate.newLatLngBounds(bounds, 60));
    } catch (e) {
      debugPrint('[MAP] Could not frame incident and responder: $e');
    }
  }
}
