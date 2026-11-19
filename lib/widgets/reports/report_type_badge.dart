import 'package:flutter/material.dart';

import '/enum/report_type.dart';

/// How a report originated, as a colour-coded pill: SMS (logged by a
/// dispatcher from a text), Walk-in (logged at the station), Normal (mobile
/// app), Pre-call guidance and Quick.
/// Each type has its own colour and icon, so dispatchers can tell them apart
/// at a glance.
class ReportTypeBadge extends StatelessWidget {
  final ReportType type;

  const ReportTypeBadge({super.key, required this.type});

  static Color colorFor(ReportType type) => switch (type) {
        ReportType.sms => const Color(0xFF0369A1),
        ReportType.normal => const Color(0xFF475569),
        ReportType.preCallGuidance => const Color(0xFF7C3AED),
        ReportType.quick => const Color(0xFFB45309),
        ReportType.walkIn => const Color(0xFF0F766E),
      };

  static IconData iconFor(ReportType type) => switch (type) {
        ReportType.sms => Icons.sms_outlined,
        ReportType.normal => Icons.smartphone_outlined,
        ReportType.preCallGuidance => Icons.fact_check_outlined,
        ReportType.quick => Icons.bolt_outlined,
        ReportType.walkIn => Icons.directions_walk_outlined,
      };

  @override
  Widget build(BuildContext context) {
    final color = colorFor(type);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withValues(alpha: 0.45)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(iconFor(type), size: 13, color: color),
          const SizedBox(width: 5),
          Text(
            type.label,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}
