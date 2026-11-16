import 'package:flutter/material.dart';

import '/utils/admin/waiting_time.dart';
import '/utils/app_colors.dart';

/// "Waiting 18h" in a container coloured by urgency: subtle grey under 24 h,
/// amber from 24 to 48 h, red beyond that.
class WaitingTimeChip extends StatelessWidget {
  final Duration waited;

  /// Shown on hover: when the account started waiting.
  final String? tooltip;

  const WaitingTimeChip({super.key, required this.waited, this.tooltip});

  @override
  Widget build(BuildContext context) {
    final (Color text, Color background, Color border) =
        switch (WaitingTime.levelOf(waited)) {
      WaitingLevel.normal => (
          AppColors.text2,
          AppColors.dashBg,
          AppColors.border,
        ),
      WaitingLevel.warning => (
          AppColors.priorityMedium,
          AppColors.priorityMediumBg,
          const Color(0xFFFFCC80),
        ),
      WaitingLevel.critical => (
          AppColors.priorityHigh,
          AppColors.priorityHighBg,
          const Color(0xFFEF9A9A),
        ),
    };

    final chip = Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: border),
      ),
      child: Text(
        WaitingTime.label(waited),
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: text,
        ),
      ),
    );

    return tooltip == null ? chip : Tooltip(message: tooltip!, child: chip);
  }
}
