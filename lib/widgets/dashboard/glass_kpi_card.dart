import 'package:flutter/material.dart';

import '/utils/glass_theme.dart';
import '/widgets/glass/glass_card.dart';
import '/widgets/glass/glass_pieces.dart';

/// One of the four summary tiles at the top of the dashboard: caps label,
/// big mono number, a caption, a tinted icon tile and a thin progress bar.
class GlassKpiCard extends StatelessWidget {
  const GlassKpiCard({
    super.key,
    required this.label,
    required this.value,
    required this.icon,
    required this.iconBackground,
    required this.iconForeground,
    required this.iconBorder,
    required this.barColor,
    this.caption = '',
    this.captionColor = GlassColors.textMuted,
    this.captionLive = false,
    this.progress,
  });

  final String label;
  final String value;
  final IconData icon;
  final Color iconBackground;
  final Color iconForeground;
  final Color iconBorder;

  /// Colour of the filled part of the bar.
  final Color barColor;

  /// Small line under the number. Omitted when empty.
  final String caption;
  final Color captionColor;

  /// Shows a pinging red dot before the caption (something needs attention).
  final bool captionLive;

  /// 0..1. Null draws the empty track only (no data to fill it with).
  final double? progress;

  @override
  Widget build(BuildContext context) {
    return GlassCard(
      padding: const EdgeInsets.all(20),
      shadow: GlassShadows.kpi,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      label.toUpperCase(),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GlassText.sans(
                        size: 12,
                        weight: FontWeight.w600,
                        color: GlassColors.textMuted,
                        letterSpacing: 0.6,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      value,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GlassText.mono(
                        size: 30,
                        weight: FontWeight.w700,
                        color: GlassColors.textFull,
                        height: 1.2,
                        letterSpacing: -0.7,
                      ),
                    ),
                    if (caption.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          if (captionLive) ...[
                            const PulseDot(
                              color: GlassColors.themeRed,
                              size: 6,
                              ping: true,
                              glow: false,
                            ),
                            const SizedBox(width: 8),
                          ],
                          Expanded(
                            child: Text(
                              caption,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: GlassText.sans(
                                size: 11,
                                weight: captionLive
                                    ? FontWeight.w600
                                    : FontWeight.w500,
                                color: captionColor,
                                height: 1.3,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Container(
                width: 48,
                height: 48,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: iconBackground,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: iconBorder),
                ),
                child: Icon(icon, size: 24, color: iconForeground),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: _ProgressBar(progress: progress, color: barColor),
          ),
        ],
      ),
    );
  }
}

class _ProgressBar extends StatelessWidget {
  const _ProgressBar({required this.progress, required this.color});

  final double? progress;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final target = (progress ?? 0).clamp(0.0, 1.0);

    return ClipRRect(
      borderRadius: BorderRadius.circular(999),
      child: Container(
        height: 6,
        color: GlassColors.pageDark,
        alignment: Alignment.centerLeft,
        child: TweenAnimationBuilder<double>(
          tween: Tween<double>(end: target),
          duration: const Duration(milliseconds: 450),
          curve: Curves.easeOutCubic,
          builder: (_, value, _) => FractionallySizedBox(
            widthFactor: value,
            child: ColoredBox(color: color, child: const SizedBox.expand()),
          ),
        ),
      ),
    );
  }
}
