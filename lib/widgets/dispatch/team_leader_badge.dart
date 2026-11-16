import 'package:flutter/material.dart';

import '/utils/app_colors.dart';

/// The "Team Leader" pill shown next to a responder's name in the Responder
/// table, the details dialog and the dispatch selection dialogs (and, with
/// Teams, the team roster).
///
/// One widget so every place looks identical. [compact] is the table / list
/// size; the default is the dialog size.
class TeamLeaderBadge extends StatelessWidget {
  final bool compact;

  const TeamLeaderBadge({super.key, this.compact = false});

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: 'Team Leader',
      child: Container(
        padding: EdgeInsets.symmetric(
          horizontal: compact ? 8 : 10,
          vertical: compact ? 2 : 4,
        ),
        decoration: BoxDecoration(
          color: AppColors.warningBg,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: AppColors.warning.withValues(alpha: 0.5)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.military_tech,
              size: compact ? 13 : 15,
              color: AppColors.warning,
            ),
            const SizedBox(width: 4),
            Text(
              'Team Leader',
              style: TextStyle(
                fontSize: compact ? 11 : 12,
                fontWeight: FontWeight.w700,
                color: AppColors.warning,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
