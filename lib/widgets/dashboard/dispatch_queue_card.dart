import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/providers/dashboard_home_providers.dart';
import '/utils/glass_theme.dart';
import '/widgets/glass/glass_card.dart';
import '/widgets/glass/glass_pieces.dart';

/// Light glass card (same surface as the roster, statistics and incidents
/// cards) listing the units that are on a call or free to dispatch
/// (see [buildDispatchQueue]). Reads the live responders, reports and teams;
/// a team is one tile under its team name (hover for its members) and a lone
/// responder is one tile under their own name. Each entry's description follows
/// the live status of its report.
class DispatchQueueCard extends ConsumerWidget {
  const DispatchQueueCard({
    super.key,
    this.title = 'Tactical Dispatch Queue',
    this.subtitle = 'Live operational telemetry & routes',
    this.onViewAll,
  });

  final String title;
  final String subtitle;
  final VoidCallback? onViewAll;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final entries = ref.watch(dispatchQueueProvider);

    // Same surface as every other standard dashboard card: light tone,
    // strong fill, default radius, border and shadow.
    return GlassCard(
      strongFill: true,
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 8,
                      runSpacing: 4,
                      children: [
                        Text(
                          title,
                          style: GlassText.sans(
                            size: 16,
                            weight: FontWeight.w700,
                          ),
                        ),
                        GlassPill(
                          label: 'LIVE',
                          size: 10,
                          foreground: GlassColors.green,
                          background: GlassColors.lighterGreen,
                          border: GlassColors.green.withValues(alpha: 0.3),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 2,
                          ),
                          leading: const PulseDot(
                            color: GlassColors.green,
                            size: 6,
                            pulse: true,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: GlassText.sans(
                        size: 12,
                        color: GlassColors.textMuted,
                      ),
                    ),
                  ],
                ),
              ),
              if (onViewAll != null) ...[
                const SizedBox(width: 12),
                Padding(
                  padding: const EdgeInsets.only(top: 3),
                  child: GlassLink(
                    label: 'View All',
                    color: GlassColors.themeRed,
                    onPressed: onViewAll,
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 16),
          if (entries == null)
            const _Note('Loading units…')
          else if (entries.isEmpty)
            const _Note('No teams or units are on a call or free to dispatch.')
          else
            for (var i = 0; i < entries.length; i++) ...[
              if (i > 0) const SizedBox(height: 12),
              _QueueTile(entry: entries[i]),
            ],
        ],
      ),
    );
  }
}

class _Note extends StatelessWidget {
  const _Note(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Text(
        text,
        style: GlassText.sans(size: 12, color: GlassColors.textMuted),
      ),
    );
  }
}

class _QueueTile extends StatelessWidget {
  const _QueueTile({required this.entry});

  final DispatchQueueEntry entry;

  @override
  Widget build(BuildContext context) {
    final style = _styleFor(entry.status);
    final icon = entry.isTeam ? Icons.groups_rounded : style.icon;

    final tile = Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: GlassColors.cardBorder),
      ),
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: style.iconBackground,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: style.iconBorder),
            ),
            child: Icon(icon, size: 18, color: style.iconColor),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        entry.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GlassText.sans(
                          size: 12,
                          weight: FontWeight.w700,
                        ),
                      ),
                    ),
                    if (entry.isTeam) ...[
                      const SizedBox(width: 6),
                      GlassPill(
                        label: 'TEAM',
                        size: 9,
                        foreground: GlassColors.textMuted,
                        background: GlassColors.pageDark,
                        border: GlassColors.cardBorder,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 1,
                        ),
                      ),
                    ],
                    if (entry.status == DispatchQueueStatus.dispatched) ...[
                      const SizedBox(width: 6),
                      const PulseDot(
                        color: GlassColors.themeRed,
                        size: 6,
                        pulse: true,
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  entry.detail,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GlassText.sans(
                    size: 11,
                    color: GlassColors.textMuted,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: style.chipBackground,
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: style.chipBorder),
            ),
            child: Text(
              style.chipLabel,
              maxLines: 1,
              style: GlassText.mono(
                size: 11,
                weight: FontWeight.w700,
                color: style.chipForeground,
              ),
            ),
          ),
        ],
      ),
    );

    // A team tile lists who it covers on hover.
    if (!entry.isTeam || entry.memberNames.isEmpty) return tile;

    return Tooltip(message: entry.memberNames.join('\n'), child: tile);
  }

  static _TileStyle _styleFor(DispatchQueueStatus status) {
    switch (status) {
      case DispatchQueueStatus.dispatched:
        return const _TileStyle(
          icon: Icons.directions_car_filled_rounded,
          iconColor: GlassColors.textFull,
          iconBackground: GlassColors.lighterBlue,
          iconBorder: GlassColors.cardBorder,
          chipLabel: 'Dispatched',
          chipForeground: GlassColors.danger,
          chipBackground: GlassColors.lighterOrange,
          chipBorder: GlassColors.redTint,
        );
      case DispatchQueueStatus.onCall:
        return const _TileStyle(
          icon: Icons.assignment_ind_outlined,
          iconColor: GlassColors.textFull,
          iconBackground: GlassColors.lighterBlue,
          iconBorder: GlassColors.cardBorder,
          chipLabel: 'On Call',
          chipForeground: GlassColors.danger,
          chipBackground: GlassColors.lighterOrange,
          chipBorder: GlassColors.redTint,
        );
      case DispatchQueueStatus.onScene:
        return _TileStyle(
          icon: Icons.check_circle_rounded,
          iconColor: GlassColors.green,
          iconBackground: GlassColors.lighterGreen,
          iconBorder: GlassColors.green.withValues(alpha: 0.3),
          chipLabel: 'On Scene',
          chipForeground: GlassColors.green,
          chipBackground: GlassColors.lighterGreen,
          chipBorder: GlassColors.green.withValues(alpha: 0.3),
        );
      case DispatchQueueStatus.available:
        return _TileStyle(
          icon: Icons.badge_outlined,
          iconColor: GlassColors.textMuted,
          iconBackground: GlassColors.pageDark,
          iconBorder: GlassColors.cardBorder,
          chipLabel: 'Available',
          chipForeground: GlassColors.green,
          chipBackground: GlassColors.lighterGreen,
          chipBorder: GlassColors.green.withValues(alpha: 0.3),
        );
    }
  }
}

class _TileStyle {
  const _TileStyle({
    required this.icon,
    required this.iconColor,
    required this.iconBackground,
    required this.iconBorder,
    required this.chipLabel,
    required this.chipForeground,
    required this.chipBackground,
    required this.chipBorder,
  });

  final IconData icon;
  final Color iconColor;
  final Color iconBackground;
  final Color iconBorder;
  final String chipLabel;
  final Color chipForeground;
  final Color chipBackground;
  final Color chipBorder;
}
