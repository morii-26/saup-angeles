import 'dart:async';

import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

import '/models/responder_location_model.dart';
import '/utils/app_colors.dart';
import '/utils/eta_calculator.dart';
import '/utils/responder_tracking.dart';

/// Distance and ETA from a responder's live position to the incident, plus
/// how fresh that position is.
///
/// Takes the whole [ResponderLocationModel] rather than a bare LatLng so it
/// can show "Updated 12s ago" and flag a position that stopped updating
/// (responder app killed, phone offline) instead of presenting an old fix
/// as live. The estimate itself is the same straight-line EtaCalculator the
/// Live Incidents map overlay uses, so both always agree.
class EtaCard extends StatefulWidget {
  final ResponderLocationModel responder;
  final LatLng incident;

  /// The report is already onScene: say so instead of counting down.
  final bool isOnScene;

  const EtaCard({
    super.key,
    required this.responder,
    required this.incident,
    this.isOnScene = false,
  });

  @override
  State<EtaCard> createState() => _EtaCardState();
}

class _EtaCardState extends State<EtaCard> {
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
    final responder = widget.responder;
    final eta = EtaCalculator.estimate(
      LatLng(responder.latitude, responder.longitude),
      widget.incident,
    );

    // The responder's clock can be slightly ahead of this browser's; never
    // show a negative age.
    Duration? age = responder.age();
    if (age != null && age.isNegative) age = Duration.zero;

    // Non-null only when the position has stopped updating. Kept as its own
    // variable so no null-assertion on `age` is needed in the branch below.
    final Duration? staleAge =
        (age != null && age > ResponderTracking.staleAfter) ? age : null;
    final stale = staleAge != null;

    final String statusLabel;
    final Color statusColor;
    final IconData statusIcon;

    if (staleAge != null) {
      statusLabel = 'Last seen ${_ago(staleAge)}';
      statusColor = AppColors.priorityMedium;
      statusIcon = Icons.schedule;
    } else if (widget.isOnScene) {
      statusLabel = 'On scene';
      statusColor = AppColors.success;
      statusIcon = Icons.flag_outlined;
    } else if (eta.isArriving) {
      statusLabel = 'Arriving at the scene';
      statusColor = AppColors.success;
      statusIcon = Icons.flag_outlined;
    } else {
      statusLabel = 'En route';
      statusColor = AppColors.brand;
      statusIcon = Icons.directions_car_outlined;
    }

    final updated = age == null
        ? ''
        : age.inSeconds < 5
            ? 'Updated just now'
            : 'Updated ${_ago(age)}';

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(statusIcon, size: 16, color: statusColor),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  statusLabel,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: statusColor,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: _Metric(
                  label: 'Distance',
                  value: eta.distanceLabel,
                  dim: stale,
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
                    value: widget.isOnScene ? 'On scene' : eta.durationLabel,
                    dim: stale,
                  ),
                ),
              ),
            ],
          ),
          if (updated.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              updated,
              style: const TextStyle(fontSize: 11.5, color: AppColors.text3),
            ),
          ],
        ],
      ),
    );
  }

  static String _ago(Duration d) {
    if (d.inSeconds < 60) return '${d.inSeconds}s ago';
    if (d.inMinutes < 60) return '${d.inMinutes} min ago';

    final h = d.inHours;
    final m = d.inMinutes % 60;

    return m == 0 ? '${h}h ago' : '${h}h ${m}m ago';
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
