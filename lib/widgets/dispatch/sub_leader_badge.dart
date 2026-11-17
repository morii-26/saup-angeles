import 'package:flutter/material.dart';

import '/utils/app_colors.dart';

/// The "Sub Leader" pill shown next to a team member's name in the team
/// roster and the Teams list. Sits beside [TeamLeaderBadge] and uses the
/// blue info tone so the two roles read differently at a glance.
class SubLeaderBadge extends StatelessWidget {
  final bool compact;

  const SubLeaderBadge({super.key, this.compact = false});

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: 'Sub Leader: the team leader can hand them parts of a case '
          'from the mobile app',
      child: Container(
        padding: EdgeInsets.symmetric(
          horizontal: compact ? 8 : 10,
          vertical: compact ? 2 : 4,
        ),
        decoration: BoxDecoration(
          color: AppColors.infoBg,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: AppColors.info.withValues(alpha: 0.5)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.shield_outlined,
              size: compact ? 13 : 15,
              color: AppColors.info,
            ),
            const SizedBox(width: 4),
            Text(
              'Sub Leader',
              style: TextStyle(
                fontSize: compact ? 11 : 12,
                fontWeight: FontWeight.w700,
                color: AppColors.info,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
