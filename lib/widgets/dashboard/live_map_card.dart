import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/providers/initial_map_focus_provider.dart';
import '/utils/glass_theme.dart';
import '/widgets/glass/glass_card.dart';
import '/widgets/glass/glass_pieces.dart';
import '/widgets/map_widget.dart';

/// The dark "map" card: a glass header (pinging dot, title, status pills,
/// optional [actions]) above the live Google map. The station's name is
/// shown once, by the map's own location banner.
///
/// The reference draws a fake radar (SVG grid, sweep, hard-coded pins). Here
/// the real [MapWidget] takes that place, so the incident and responder pins
/// are the real ones.
class LiveMapCard extends ConsumerWidget {
  const LiveMapCard({
    super.key,
    this.title = 'Live Incident Map',
    this.sectorLabel = 'Angeles City',
    this.mapHeight = 410,
    this.actions = const [],
  });

  final String title;

  /// Grey pill after the title. Empty hides it.
  final String sectorLabel;
  final double mapHeight;

  /// Buttons on the right of the header (the reference has Filter and
  /// Map Layers). None by default: the dashboard map has neither feature.
  final List<Widget> actions;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return GlassCard(
      tone: GlassTone.dark,
      // The map is a platform view on web: keep it out from under a
      // BackdropFilter. The fill is nearly opaque there anyway.
      frosted: false,
      backdrop: [
        GlassGlow(
          top: -96,
          left: -96,
          color: GlassColors.themeRed.withValues(alpha: 0.2),
        ),
        GlassGlow(
          bottom: -96,
          right: -96,
          color: GlassColors.green.withValues(alpha: 0.2),
        ),
      ],
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
            decoration: BoxDecoration(
              color: GlassColors.navy900.withValues(alpha: 0.9),
              border: const Border(
                bottom: BorderSide(color: GlassColors.navyLine),
              ),
            ),
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 12,
              runSpacing: 12,
              children: [
                Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 10,
                  runSpacing: 8,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const PulseDot(
                          color: GlassColors.themeRed,
                          ringColor: GlassColors.redTint,
                          size: 12,
                          ping: true,
                        ),
                        const SizedBox(width: 10),
                        Text(
                          title,
                          style: GlassText.sans(
                            size: 16,
                            weight: FontWeight.w700,
                            color: GlassColors.onDarkFull,
                            letterSpacing: -0.2,
                          ),
                        ),
                      ],
                    ),
                    GlassPill(
                      label: 'LIVE',
                      size: 10,
                      weight: FontWeight.w600,
                      foreground: GlassColors.lighterGreen,
                      background: GlassColors.green.withValues(alpha: 0.2),
                      border: GlassColors.green.withValues(alpha: 0.3),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 2,
                      ),
                    ),
                    if (sectorLabel.isNotEmpty)
                      GlassPill(
                        label: sectorLabel,
                        size: 12,
                        weight: FontWeight.w500,
                        foreground: GlassColors.onDarkMuted,
                        background: GlassColors.navy800,
                        border: GlassColors.navyLine,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 2,
                        ),
                      ),
                  ],
                ),
                if (actions.isNotEmpty)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (var i = 0; i < actions.length; i++) ...[
                        if (i > 0) const SizedBox(width: 8),
                        actions[i],
                      ],
                    ],
                  ),
              ],
            ),
          ),
          // One station label only: MapWidget draws it (and the fallback
          // warning) itself, so nothing is layered on top here.
          // Opens on the highest-priority, latest live incident (see
          // MapWidget.initialFocus); no pins are drawn here.
          MapWidget(
            height: mapHeight,
            initialFocus: ref.watch(dashboardInitialFocusProvider),
          ),
        ],
      ),
    );
  }
}
