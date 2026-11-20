import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/providers/auth_provider.dart';
import '/providers/dashboard_home_providers.dart';
import '/providers/dashboard_navigation_provider.dart';
import '/providers/dashboard_stats_provider.dart';
import '/providers/response_time_provider.dart';
import '/state/dashboard_stats.dart';
import '/utils/admin/department_style.dart';
import '/utils/dashboard_tabs.dart';
import '/utils/glass_theme.dart';
import '/utils/response_time.dart';
import '/viewmodels/reports_viewmodel.dart';
import '/widgets/common/responsive_card_row.dart';
import '/widgets/dashboard/dispatch_queue_card.dart';
import '/widgets/dashboard/glass_incidents_card.dart';
import '/widgets/dashboard/glass_kpi_card.dart';
import '/widgets/dashboard/incident_stats_card.dart';
import '/widgets/dashboard/live_map_card.dart';
import '/widgets/dashboard/responders_on_duty_card.dart';
import '/widgets/reports/report_detail_dialog.dart';

/// The dispatcher's home tab, in the frosted-glass layout:
///
///  * a row of four KPI cards;
///  * wide windows: the map and the incidents table on the left (8/12), the
///    dispatch queue, roster and today's statistics on the right (4/12);
///  * narrower windows: everything stacked, the three side cards two per row
///    while there is room for it.
class DashboardHomeView extends ConsumerStatefulWidget {
  const DashboardHomeView({super.key});

  @override
  ConsumerState<DashboardHomeView> createState() => _DashboardHomeViewState();
}

class _DashboardHomeViewState extends ConsumerState<DashboardHomeView> {
  static const _gap = 24.0;

  @override
  void initState() {
    super.initState();

    // The KPI cards and the incidents table read the reports stream, and the
    // dashboard is usually the first tab shown, so start it here too (the
    // other tabs do the same in their own initState).
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;

      ref.read(reportProvider.notifier).watchReports();
    });
  }

  void _openTab(int tab) =>
      ref.read(dashboardNavigationProvider.notifier).select(tab);

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final pad = constraints.maxWidth >= 1100
            ? 32.0
            : (constraints.maxWidth >= 600 ? 24.0 : 16.0);
        final inner = constraints.maxWidth - pad * 2;

        final map = const LiveMapCard();
        final incidents = _buildIncidents();
        const queue = _QueueSlot();
        const roster = _RosterSlot();
        const stats = IncidentStatsCard();

        final Widget layout;

        if (inner >= GlassBreakpoints.twoColumn) {
          layout = Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                flex: 8,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [map, const SizedBox(height: _gap), incidents],
                ),
              ),
              const SizedBox(width: _gap),
              Expanded(
                flex: 4,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    queue,
                    const SizedBox(height: _gap),
                    roster,
                    const SizedBox(height: _gap),
                    stats,
                  ],
                ),
              ),
            ],
          );
        } else {
          final pair = inner >= GlassBreakpoints.sideCardsPair;
          final sideWidth = pair ? (inner - _gap) / 2 : inner;

          layout = Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              map,
              const SizedBox(height: _gap),
              incidents,
              const SizedBox(height: _gap),
              Wrap(
                spacing: _gap,
                runSpacing: _gap,
                children: [
                  SizedBox(width: sideWidth, child: queue),
                  SizedBox(width: sideWidth, child: roster),
                  SizedBox(width: sideWidth, child: stats),
                ],
              ),
            ],
          );
        }

        return SingleChildScrollView(
          padding: EdgeInsets.all(pad),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _buildKpiRow(),
              const SizedBox(height: _gap),
              layout,
            ],
          ),
        );
      },
    );
  }

  // ─── KPI cards ──────────────────────────────────────────────────────────

  /// "—" while a number hasn't loaded yet, so 0 always means a real zero.
  String _count(int? value) => value?.toString() ?? '—';

  Widget _buildKpiRow() {
    final DashboardStats stats = ref.watch(dashboardStatsProvider);
    final summary = ref.watch(activeReportsSummaryProvider);

    final dispatched = stats.dispatchedUnits;
    final available = stats.availableUnits;
    final busy = dispatched ?? 0;
    final free = available ?? 0;
    final fleet = busy + free;
    final loaded = dispatched != null && available != null;

    final critical = summary.criticalAwaitingUnit;

    return ResponsiveCardRow(
      gap: 20,
      minCardWidth: 220,
      children: [
        GlassKpiCard(
          label: 'Active Reports',
          value: _count(stats.activeReports),
          icon: Icons.emergency_rounded,
          iconBackground: GlassColors.lighterRed,
          iconForeground: GlassColors.themeRed,
          iconBorder: GlassColors.redTint,
          barColor: GlassColors.themeRed,
          // The bar is how much of the open work already has a unit.
          progress: stats.reportsLoaded ? summary.coverage : null,
          caption: !stats.reportsLoaded
              ? ''
              : (critical > 0
                  ? '$critical Critical awaiting unit'
                  : 'No critical reports waiting'),
          captionColor:
              critical > 0 ? GlassColors.danger : GlassColors.textMuted,
          captionLive: stats.reportsLoaded && critical > 0,
        ),
        GlassKpiCard(
          label: 'Dispatched Units',
          value: _count(dispatched),
          icon: Icons.directions_car_filled_outlined,
          iconBackground: GlassColors.lighterOrange,
          iconForeground: GlassColors.textFull,
          iconBorder: GlassColors.cardBorder,
          barColor: GlassColors.lighterOrange,
          progress: loaded ? (fleet == 0 ? 0.0 : busy / fleet) : null,
          caption: 'Currently on a call',
        ),
        GlassKpiCard(
          label: 'Available Units',
          value: _count(available),
          icon: Icons.verified_user_rounded,
          iconBackground: GlassColors.lighterGreen,
          iconForeground: GlassColors.green,
          iconBorder: GlassColors.green.withValues(alpha: 0.2),
          barColor: GlassColors.lighterGreen,
          progress: loaded ? (fleet == 0 ? 0.0 : free / fleet) : null,
          caption: 'On duty and free to dispatch',
          captionColor: GlassColors.green,
        ),
        GlassKpiCard(
          label: 'Avg Response Time',
          value: stats.reportsLoaded
              ? formatResponseTime(stats.averageResponseTime)
              : '—',
          // Uses the app-wide response-time frame (default: this week).
          caption: stats.reportsLoaded
              ? ref.watch(responseTimeFrameProvider).currentLabel
              : '',
          icon: Icons.timer_outlined,
          iconBackground: GlassColors.lighterBlue,
          iconForeground: GlassColors.textFull,
          iconBorder: GlassColors.cardBorder,
          barColor: GlassColors.lighterBlue,
        ),
      ],
    );
  }

  // ─── Active incidents (view-only) ───────────────────────────────────────

  /// The top few unresolved incidents by priority (Critical first, then
  /// newest), with no pagination. View opens the
  /// read-only detail dialog (no Dispatch, no priority editing), exactly like
  /// before; pass `onDispatch` to give each unassigned row a Dispatch button.
  Widget _buildIncidents() {
    final reportState = ref.watch(reportProvider);
    final latest = ref.watch(latestActiveIncidentsProvider);
    final totalActive = ref.watch(
      activeReportsSummaryProvider.select((s) => s.active),
    );
    final department = ref.watch(
      currentDispatcherProvider.select((d) => d?.department),
    );

    return GlassIncidentsCard(
      title: department == null
          ? 'Active Incidents'
          : 'Active ${department.label} Incidents',
      reports: latest,
      totalActive: totalActive,
      isLoading: reportState.isLoading,
      errorMessage: reportState.errorMessage,
      onViewAll: () => _openTab(DashboardTabs.liveIncidents),
      onView: (report) => showReportDetailDialog(
        context,
        report.reportID,
        allowDispatch: false,
        allowPriorityEdit: false,
      ),
    );
  }
}

/// Own widgets so the two cards' navigation callbacks come from a Consumer
/// without rebuilding the whole home tab.
class _QueueSlot extends ConsumerWidget {
  const _QueueSlot();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return DispatchQueueCard(
      onViewAll: () => ref
          .read(dashboardNavigationProvider.notifier)
          .select(DashboardTabs.liveIncidents),
    );
  }
}

class _RosterSlot extends ConsumerWidget {
  const _RosterSlot();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return RespondersOnDutyCard(
      onOpenRoster: () => ref
          .read(dashboardNavigationProvider.notifier)
          .select(DashboardTabs.responders),
    );
  }
}
