import 'package:flutter/material.dart';

import '/utils/app_colors.dart';
import '/utils/glass_dashboard_theme.dart';
import '/utils/glass_theme.dart';
import 'responsive_card_row.dart';

/// One summary tile. Used by the dispatcher home tab, the Super Admin
/// overview and the Super Admin reports header, so every dashboard shows the
/// same card.
class DashboardStatCard extends StatelessWidget {
  final IconData icon;
  final Color iconBg;
  final Color iconColor;
  final String value;
  final String label;

  /// Small grey line under the label. Omitted when empty.
  final String note;

  const DashboardStatCard({
    super.key,
    required this.icon,
    required this.iconBg,
    required this.iconColor,
    required this.value,
    required this.label,
    this.note = '',
  });

  @override
  Widget build(BuildContext context) {
    // A faint tint of the card's own accent on the surface and the border:
    // enough to tell cards apart at a glance without colouring the page.
    final surface = Color.alphaBlend(
      iconColor.withValues(alpha: 0.035),
      Colors.white,
    );
    final edge = Color.alphaBlend(
      iconColor.withValues(alpha: 0.16),
      AppColors.border,
    );

    // Dispatcher Dashboard (glass theme): translucent white with a faint tint
    // of the accent, white hairline and the KPI shadow. Super Admin: as before.
    final decoration = isGlass(context)
        ? BoxDecoration(
            color: Color.alphaBlend(
              iconColor.withValues(alpha: 0.05),
              GlassColors.lightCardFill,
            ),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: Color.alphaBlend(
                iconColor.withValues(alpha: 0.18),
                GlassColors.lightCardBorder,
              ),
            ),
            boxShadow: GlassShadows.kpi,
          )
        : BoxDecoration(
            color: surface,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: edge),
          );

    return Container(
      // Same minimum height with or without a note, so cards that wrap onto
      // several rows (narrow window) still line up.
      constraints: const BoxConstraints(minHeight: 92),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: decoration,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 38,
            height: 38,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: iconBg,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, size: 19, color: iconColor),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: AppColors.text2,
                    letterSpacing: 0.1,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 24,
                    fontWeight: FontWeight.w800,
                    color: AppColors.text1,
                    letterSpacing: -0.5,
                    height: 1.15,
                  ),
                ),
                if (note.isNotEmpty) ...[
                  const SizedBox(height: 3),
                  Text(
                    note,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 11,
                      color: AppColors.text3,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Lays [cards] out in one equal-width row with 16px gaps, wrapping to
/// several rows on a narrow window (see [ResponsiveCardRow]).
class DashboardStatRow extends StatelessWidget {
  final List<DashboardStatCard> cards;

  const DashboardStatRow({super.key, required this.cards});

  @override
  Widget build(BuildContext context) {
    return ResponsiveCardRow(minCardWidth: 200, children: cards);
  }
}

/// The white, rounded, bordered container every dashboard section sits in.
class DashboardSectionCard extends StatelessWidget {
  final Widget child;

  const DashboardSectionCard({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      decoration: panelDecoration(context),
      child: child,
    );
  }
}
