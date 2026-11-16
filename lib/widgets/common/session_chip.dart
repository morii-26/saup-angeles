import 'package:flutter/material.dart';

import '/utils/app_colors.dart';
import 'user_avatar.dart';

/// Profile avatar, name and a green "Active session" line, shown at the right
/// of the dashboard header. Tapping it opens the Profile tab.
class SessionChip extends StatelessWidget {
  final String name;
  final String roleLabel;
  final String? photoUrl;
  final VoidCallback? onTap;

  /// True on the dark glass header of the Dispatcher Dashboard.
  final bool onDark;

  const SessionChip({
    super.key,
    required this.name,
    required this.roleLabel,
    this.photoUrl,
    this.onTap,
    this.onDark = false,
  });

  @override
  Widget build(BuildContext context) {
    // Phones/narrow windows: avatar only.
    final showText = MediaQuery.sizeOf(context).width >= 760;

    return MouseRegion(
      cursor: onTap == null ? MouseCursor.defer : SystemMouseCursors.click,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          padding: EdgeInsets.fromLTRB(6, 6, showText ? 14 : 6, 6),
          decoration: BoxDecoration(
            color: onDark ? const Color(0xE60A0F1D) : AppColors.dashBg,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: onDark ? const Color(0xFF232A3B) : AppColors.border,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              UserAvatar(photoUrl: photoUrl, radius: 16),
              if (showText) ...[
                const SizedBox(width: 10),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 180),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: onDark ? const Color(0xFFF2F2F2) : AppColors.text1,
                        ),
                      ),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 7,
                            height: 7,
                            decoration: const BoxDecoration(
                              color: AppColors.success,
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 5),
                          Flexible(
                            child: Text(
                              'Active session  ·  $roleLabel',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11,
                                color: onDark ? const Color(0xFFB3B3B3) : AppColors.text2,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
