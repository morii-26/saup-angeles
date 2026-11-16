import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/providers/dashboard_home_providers.dart';
import '/utils/glass_theme.dart';
import '/widgets/glass/glass_card.dart';

/// "Incident Statistics (Today)": four coloured tiles and a clearance bar,
/// for the reports created today by the app clock (see [computeTodayStats]).
class IncidentStatsCard extends ConsumerWidget {
  const IncidentStatsCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final stats = ref.watch(todayIncidentStatsProvider);

    return GlassCard(
      strongFill: true,
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Incident Statistics (Today)',
            style: GlassText.sans(size: 16, weight: FontWeight.w700),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: _StatTile(
                  icon: Icons.assignment_outlined,
                  label: 'Total Incidents',
                  value: '${stats.total}',
                  background: GlassColors.page,
                  border: GlassColors.cardBorder,
                  labelColor: GlassColors.textMuted,
                  valueColor: GlassColors.textFull,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _StatTile(
                  icon: Icons.warning_amber_rounded,
                  label: 'High Priority',
                  value: '${stats.highPriority}',
                  background: GlassColors.lighterRed,
                  border: GlassColors.redTint,
                  labelColor: GlassColors.danger,
                  valueColor: GlassColors.danger,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: _StatTile(
                  icon: Icons.check_rounded,
                  label: 'Resolved',
                  value: '${stats.resolved}',
                  background: GlassColors.lighterGreen,
                  border: GlassColors.green.withValues(alpha: 0.2),
                  labelColor: GlassColors.green,
                  valueColor: GlassColors.green,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _StatTile(
                  icon: Icons.trending_up_rounded,
                  label: 'Resolution Rate',
                  value: '${stats.resolutionPercent}%',
                  background: GlassColors.lighterBlue,
                  border: GlassColors.cardBorder,
                  labelColor: GlassColors.textFull,
                  valueColor: GlassColors.textFull,
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Flexible(
                child: Text(
                  'Daily Clearance Goal',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GlassText.sans(
                    size: 11,
                    color: GlassColors.textMuted,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                '${stats.resolved} of ${stats.total} Incidents',
                maxLines: 1,
                style: GlassText.sans(size: 11, weight: FontWeight.w700),
              ),
            ],
          ),
          const SizedBox(height: 4),
          _ClearanceBar(value: stats.resolutionRate),
        ],
      ),
    );
  }
}

class _StatTile extends StatelessWidget {
  const _StatTile({
    required this.icon,
    required this.label,
    required this.value,
    required this.background,
    required this.border,
    required this.labelColor,
    required this.valueColor,
  });

  final IconData icon;
  final String label;
  final String value;
  final Color background;
  final Color border;
  final Color labelColor;
  final Color valueColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 14, color: labelColor),
              const SizedBox(width: 4),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GlassText.sans(
                    size: 11,
                    weight: FontWeight.w600,
                    color: labelColor,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            value,
            maxLines: 1,
            style: GlassText.mono(
              size: 24,
              weight: FontWeight.w700,
              color: valueColor,
              height: 1.2,
            ),
          ),
        ],
      ),
    );
  }
}

class _ClearanceBar extends StatelessWidget {
  const _ClearanceBar({required this.value});

  final double value;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 8,
      decoration: BoxDecoration(
        color: GlassColors.pageDark,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: GlassColors.cardBorder.withValues(alpha: 0.6),
        ),
      ),
      clipBehavior: Clip.antiAlias,
      alignment: Alignment.centerLeft,
      child: TweenAnimationBuilder<double>(
        tween: Tween<double>(end: value.clamp(0.0, 1.0)),
        duration: const Duration(milliseconds: 450),
        curve: Curves.easeOutCubic,
        builder: (_, v, _) => FractionallySizedBox(
          widthFactor: v,
          child: const DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.all(Radius.circular(999)),
              gradient: LinearGradient(
                colors: [
                  GlassColors.themeRed,
                  GlassColors.lighterOrange,
                  GlassColors.green,
                ],
              ),
            ),
            child: SizedBox.expand(),
          ),
        ),
      ),
    );
  }
}
