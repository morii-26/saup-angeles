import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/models/report_model.dart';
import '/providers/dashboard_map_provider.dart';
import '/providers/initial_map_focus_provider.dart';
import '/providers/selected_incident_provider.dart';
import '/utils/glass_theme.dart';
import '/widgets/glass/glass_card.dart';
import '/widgets/glass/glass_pieces.dart';
import '/widgets/map_widget.dart';
import '/widgets/reports/report_detail_dialog.dart';

/// The dark "map" card: a glass header (pinging dot, title, status pills,
/// optional [actions]) above the live Google map. The station's name is
/// shown once, by the map's own location banner.
///
/// The reference draws a fake radar (SVG grid, sweep, hard-coded pins). Here
/// the real [MapWidget] takes that place, with the same incident pins as the
/// Live Incidents tab (department colour + glyph + priority dot, highlighted
/// when selected, with the accuracy circle). They come from
/// [dashboardMapReportsProvider]: every live incident of the station inside
/// Angeles City, kept in step with the reports stream.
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

  /// A pin was tapped: highlight it and open the read-only report dialog, the
  /// same one the dashboard's incidents table opens (no Dispatch, no priority
  /// editing; those stay on the Live Incidents tab).
  ///
  /// The highlight lasts only while the dialog is open. It is cleared when
  /// the dialog closes (if nothing else was selected meanwhile), so a pin
  /// tapped here never leaks into the Live Incidents map, which would
  /// otherwise open on it, and the dashboard map still opens on the highest
  /// priority incident next time.
  void _openReport(BuildContext context, ReportModel report) {
    // Captured now: the card may be gone by the time the dialog closes.
    final container = ProviderScope.containerOf(context);

    container.read(selectedIncidentProvider.notifier).select(report);

    showReportDetailDialog(
      context,
      report.reportID,
      allowDispatch: false,
      allowPriorityEdit: false,
    ).whenComplete(() {
      final selected = container.read(selectedIncidentProvider).reportId;

      if (selected == report.reportID) {
        container.read(selectedIncidentProvider.notifier).clear();
      }
    });
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Rebuilds only when a pin actually changes (see DashboardMapReports).
    final pins = ref.watch(dashboardMapReportsProvider);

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
                    // A live incident with no usable location, or one outside
                    // Angeles City, has no pin. Say so rather than hide it.
                    if (pins.outsideCity > 0)
                      Tooltip(
                        message: 'Live incidents without a location inside '
                            'Angeles City are not drawn. They are still '
                            'listed in the incidents table.',
                        child: GlassPill(
                          label: '${pins.outsideCity} not on map',
                          size: 11,
                          weight: FontWeight.w600,
                          foreground: GlassColors.lighterOrange,
                          background: GlassColors.danger.withValues(alpha: 0.25),
                          border: GlassColors.danger.withValues(alpha: 0.45),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 2,
                          ),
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
          // MapWidget.initialFocus). The pins, accuracy circles, camera
          // lock to Angeles City and the "All Incidents" / "Go to station"
          // buttons are MapWidget's own, exactly as on Live Incidents.
          MapWidget(
            height: mapHeight,
            reports: pins.reports,
            showAllIncidentsButton: true,
            initialFocus: ref.watch(dashboardInitialFocusProvider),
            onReportTap: (report) => _openReport(context, report),
          ),
        ],
      ),
    );
  }
}
