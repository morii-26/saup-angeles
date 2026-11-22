import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

import '/models/report_model.dart';
import '/models/responder_location_model.dart';
import '/utils/app_colors.dart';
import '/utils/eta_calculator.dart';
import '/utils/responder_tracking.dart';

/// Overlay on the Live Incidents map for a selected, dispatched report:
/// who was sent, whether their live position is current, and how far / how
/// long they are from the incident.
class ResponderEtaCard extends StatefulWidget {
  final ReportModel report;
  final AsyncValue<ResponderLocationModel?> location;
  final VoidCallback onViewDetails;
  final VoidCallback onClose;

  const ResponderEtaCard({
    super.key,
    required this.report,
    required this.location,
    required this.onViewDetails,
    required this.onClose,
  });

  @override
  State<ResponderEtaCard> createState() => _ResponderEtaCardState();
}

class _ResponderEtaCardState extends State<ResponderEtaCard> {
  Timer? _tick;

  @override
  void initState() {
    super.initState();

    // "Updated 12s ago" and the stale check need a clock even when no new
    // position arrives.
    _tick = Timer.periodic(const Duration(seconds: 10), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final report = widget.report;
    final tracking = ResponderTracking.from(
      location: widget.location,
      incident: LatLng(report.currentLocation.latitude, report.currentLocation.longitude),
    );
    final eta = tracking.eta;

    final (Color statusColor, IconData statusIcon) = switch (tracking.status) {
      ResponderTrackingStatus.live => (
          eta!.isArriving ? AppColors.success : AppColors.brand,
          eta.isArriving ? Icons.flag_outlined : Icons.directions_car_outlined,
        ),
      ResponderTrackingStatus.stale => (
          AppColors.priorityMedium,
          Icons.schedule,
        ),
      ResponderTrackingStatus.unavailable => (
          AppColors.error,
          Icons.signal_wifi_off_outlined,
        ),
      ResponderTrackingStatus.connecting ||
      ResponderTrackingStatus.waiting => (
          AppColors.text2,
          Icons.hourglass_empty,
        ),
    };

    final name = report.assignedResponderName.trim();
    final dim = tracking.status == ResponderTrackingStatus.stale;

    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 400),
      child: Material(
        color: Colors.white,
        elevation: 4,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 6, 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 10,
                    height: 10,
                    decoration: const BoxDecoration(
                      color: Color(0xFF007FFF), // same azure as the map pin
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      name.isEmpty ? 'Assigned responder' : name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: AppColors.text1,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Stop following',
                    visualDensity: VisualDensity.compact,
                    iconSize: 18,
                    onPressed: widget.onClose,
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: Row(
                  children: [
                    if (tracking.status == ResponderTrackingStatus.connecting)
                      const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    else
                      Icon(statusIcon, size: 16, color: statusColor),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        tracking.statusLabel,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: statusColor,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              if (tracking.unavailableHint != null)
                Padding(
                  padding: const EdgeInsets.only(top: 2, right: 8),
                  child: Text(
                    tracking.unavailableHint!,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 11.5,
                      color: AppColors.text3,
                    ),
                  ),
                ),
              const SizedBox(height: 10),
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: Row(
                  children: [
                    Expanded(
                      child: _Metric(
                        label: 'Distance',
                        value: eta?.distanceLabel ?? '-',
                        dim: dim,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Tooltip(
                        message:
                            'Estimated from the straight-line distance '
                            '(x${EtaCalculator.roadFactor}) at '
                            '${EtaCalculator.avgSpeedKmh.round()} km/h. '
                            'Live traffic is not included.',
                        child: _Metric(
                          label: 'ETA',
                          value: eta?.durationLabel ?? '-',
                          dim: dim,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 4),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      tracking.updatedLabel.isEmpty
                          ? report.referenceNumber
                          : '${report.referenceNumber}  -  '
                              '${tracking.updatedLabel}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 11.5,
                        color: AppColors.text3,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: widget.onViewDetails,
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                    ),
                    child: const Text('View details'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Metric extends StatelessWidget {
  final String label;
  final String value;
  final bool dim;

  const _Metric({required this.label, required this.value, required this.dim});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: AppColors.dashBg,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label.toUpperCase(),
            style: const TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w600,
              letterSpacing: 0.6,
              color: AppColors.text2,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w700,
              color: dim ? AppColors.text3 : AppColors.text1,
            ),
          ),
        ],
      ),
    );
  }
}