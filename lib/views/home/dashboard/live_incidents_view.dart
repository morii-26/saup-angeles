import 'package:flutter/material.dart';
import '/services/clock/app_clock.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart' show CameraPosition;

import '/enum/report_status.dart';
import '/enum/report_priority.dart';
import '/enum/report_type.dart';
import '/models/report_model.dart';
import '/providers/police_dispatcher_provider.dart';
import '/providers/selected_incident_provider.dart';
import '/utils/app_colors.dart';
import '/utils/report_priority_style.dart';
import '/viewmodels/report_pagination_viewmodel.dart';
import '/viewmodels/report_filter_viewmodel.dart';
import '/state/report_filter_state.dart';
import '/viewmodels/reports_viewmodel.dart';
import '/widgets/reports/available_responders_dialog.dart';
import '/widgets/reports/fire_report_filters.dart';
import '/providers/fire_dispatcher_provider.dart';
import '/widgets/reports/full_map_dialog.dart';
import '/widgets/reports/ingest_sms_report_dialog.dart';
import '/widgets/reports/walk_in_report_dialog.dart';
import '/widgets/reports/paginated_reports_table.dart';
import '/widgets/reports/police_report_filters.dart';
import '/widgets/reports/report_detail_dialog.dart';
import '/widgets/reports/responder_tracking_dialog.dart';

import 'package:capstone_web/widgets/map_widget.dart';
import '/widgets/common/app_dialog.dart';
import '/utils/glass_dashboard_theme.dart';
import '/widgets/glass/glass_dropdown.dart';

class LiveIncidentsView extends ConsumerStatefulWidget {
  const LiveIncidentsView({super.key});

  @override
  ConsumerState<LiveIncidentsView> createState() => _LiveIncidentsViewState();
}

class _LiveIncidentsViewState extends ConsumerState<LiveIncidentsView> {
  // Used to scroll the map back into view when "Go to pin" is pressed from a
  // table row that sits below the fold.
  final _mapKey = GlobalKey();

  @override
  void initState() {
    super.initState();

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;

      ref.read(reportProvider.notifier).watchReports();
    });
  }

  @override
  Widget build(BuildContext context) {
    final reportState = ref.watch(reportProvider);
    final filter = ref.watch(liveIncidentsFilterProvider);

    // Only pending / accepted / dispatched / onScene, further narrowed by
    // this tab's own status/priority filters. The map gets all of them;
    // the table gets the current page.
    final activeReports = ref.watch(activeReportsProvider);
    final page = ref.watch(reportPageProvider);

    final selectedReportId = ref.watch(
      selectedIncidentProvider.select((s) => s.reportId),
    );

    final pagination = ref.read(reportPaginationProvider.notifier);

    return SingleChildScrollView(
      padding: const EdgeInsets.all(28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildMapSection(activeReports),
          const SizedBox(height: 16),
          // One compact row of filters and actions, directly above the table
          // it controls.
          _buildToolbar(filter),
          const SizedBox(height: 12),
          PaginatedReportsTable(
            title: 'Active Incidents',
            page: page,
            isLoading: reportState.isLoading,
            errorMessage: reportState.errorMessage,
            emptyTitle: 'No active incidents',
            emptySubtitle: 'Incidents will appear here once reported',
            onView: _openReport,
            onFocusOnMap: _focusOnMap,
            onTrack: (report) =>
                showResponderTrackingDialog(context, report.reportID),
            selectedReportId: selectedReportId,
            showProximity: true,
            headerAction: const _DensityLegend(),
            onPrevious: pagination.previous,
            onNext: pagination.next,
          ),
          const SizedBox(height: 28),
        ],
      ),
    );
  }

  // ─── Toolbar (filters + actions) ────────────────────────────────────────

  Widget _buildToolbar(ReportFilterState filter) {
    final filters = <Widget>[
      GlassDropdown<ReportStatus?>(
        value: filter.selectedStatus,
        hint: 'Status',
        items: [
          const DropdownMenuItem(value: null, child: Text('All Statuses')),
          ...liveReportStatuses.map(
            (status) => DropdownMenuItem(
              value: status,
              child: Text(_statusLabel(status)),
            ),
          ),
        ],
        onChanged: (status) {
          ref.read(liveIncidentsFilterProvider.notifier).filterByStatus(status);
          ref.read(reportPaginationProvider.notifier).firstPage();
        },
      ),
      GlassDropdown<ReportPriorityEnum?>(
        value: filter.selectedPriority,
        hint: 'Priority',
        items: [
          const DropdownMenuItem(value: null, child: Text('All Priorities')),
          ...ReportPriorityEnum.values.map(
            (priority) => DropdownMenuItem(
              value: priority,
              child: Text(priorityLabel(priority)),
            ),
          ),
        ],
        onChanged: (priority) {
          ref
              .read(liveIncidentsFilterProvider.notifier)
              .filterByPriority(priority);
          ref.read(reportPaginationProvider.notifier).firstPage();
        },
      ),
      GlassDropdown<ReportType?>(
        value: filter.reportType,
        hint: 'Report Type',
        items: [
          const DropdownMenuItem(value: null, child: Text('All Report Types')),
          ...ReportType.values.map(
            (type) => DropdownMenuItem(value: type, child: Text(type.label)),
          ),
        ],
        onChanged: (type) {
          ref.read(liveIncidentsFilterProvider.notifier).filterByReportType(type);
          ref.read(reportPaginationProvider.notifier).firstPage();
        },
      ),
      if (ref.watch(isPoliceDispatcherProvider))
        PoliceReportFilters(
          filterProvider: liveIncidentsFilterProvider,
          onChanged: ref.read(reportPaginationProvider.notifier).firstPage,
        ),
      if (ref.watch(isFireDispatcherProvider))
        FireReportFilters(
          filterProvider: liveIncidentsFilterProvider,
          onChanged: ref.read(reportPaginationProvider.notifier).firstPage,
        ),
      OutlinedButton.icon(
        onPressed: () => _pickDateRange(filter),
        style: _compactButton,
        icon: const Icon(Icons.calendar_today_outlined, size: 16),
        label: Text(_dateRangeLabel(filter)),
      ),
      TextButton.icon(
        onPressed: () {
          ref.read(liveIncidentsFilterProvider.notifier).clearFilters();
          ref.read(reportPaginationProvider.notifier).firstPage();
        },
        style: _compactTextButton,
        icon: const Icon(Icons.filter_alt_off_outlined, size: 16),
        label: const Text('Reset'),
      ),
    ];

    final actions = <Widget>[
      OutlinedButton.icon(
        onPressed: _openAvailableResponders,
        style: _compactButton,
        icon: const Icon(Icons.groups_outlined, size: 16),
        label: const Text('Available Responders'),
      ),
      FilledButton.icon(
        onPressed: () => showLogSmsReportDialog(context, ref),
        style: FilledButton.styleFrom(
          visualDensity: VisualDensity.compact,
          minimumSize: const Size(0, 38),
        ),
        icon: const Icon(Icons.sms_outlined, size: 16),
        label: const Text('Log SMS Report'),
      ),
      OutlinedButton.icon(
        onPressed: () => showLogWalkInReportDialog(context, ref),
        style: _compactButton,
        icon: const Icon(Icons.directions_walk_outlined, size: 16),
        label: const Text('Log Walk-in Report'),
      ),
    ];

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: panelDecoration(context, radius: 12),
      // Filters on the left, actions on the right. On a narrow window the
      // actions drop under the filters instead of squeezing them.
      child: LayoutBuilder(
        builder: (context, constraints) {
          final filterWrap = Wrap(
            spacing: 10,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: filters,
          );
          final actionWrap = Wrap(
            spacing: 10,
            runSpacing: 8,
            alignment: WrapAlignment.end,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: actions,
          );

          if (constraints.maxWidth < 900) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                filterWrap,
                const SizedBox(height: 8),
                actionWrap,
              ],
            );
          }

          return Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(child: filterWrap),
              const SizedBox(width: 16),
              actionWrap,
            ],
          );
        },
      ),
    );
  }

  static final ButtonStyle _compactButton = OutlinedButton.styleFrom(
    visualDensity: VisualDensity.compact,
    minimumSize: const Size(0, 38),
  );

  static final ButtonStyle _compactTextButton = TextButton.styleFrom(
    visualDensity: VisualDensity.compact,
    minimumSize: const Size(0, 38),
  );

  /// Same picker and bounds as the Reports tab. Writes to this tab's own
  /// filter instance, so it never affects the Reports tab's date range.
  Future<void> _pickDateRange(ReportFilterState filter) async {
    final now = AppClock.now();

    final initialRange =
        (filter.filterStartDate != null && filter.filterEndDate != null)
            ? DateTimeRange(
                start: filter.filterStartDate!,
                end: filter.filterEndDate!,
              )
            : null;

    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(now.year - 5),
      lastDate: DateTime(now.year + 1),
      initialDateRange: initialRange,
    );

    if (picked == null) return;
    if (!mounted) return;

    ref.read(liveIncidentsFilterProvider.notifier).filterByDateRange(
          picked.start,
          picked.end,
        );
    ref.read(reportPaginationProvider.notifier).firstPage();
  }

  String _dateRangeLabel(ReportFilterState filter) {
    final start = filter.filterStartDate;
    final end = filter.filterEndDate;

    if (start == null || end == null) return 'Date';

    return '${_formatDate(start)} – ${_formatDate(end)}';
  }

  String _formatDate(DateTime date) {
    return '${date.month}/${date.day}/${date.year}';
  }

  String _statusLabel(ReportStatus status) {
    switch (status) {
      case ReportStatus.pending:
        return 'Pending';
      case ReportStatus.accepted:
        return 'Accepted';
      case ReportStatus.dispatched:
        return 'Dispatched';
      case ReportStatus.onScene:
        return 'On Scene';
      case ReportStatus.held:
        return 'On Hold';
      case ReportStatus.resolved:
        return 'Resolved';
    }
  }

  // ─── Open report (View button) ──────────────────────────────────────────

  /// View just opens the detail dialog. It no longer changes the report's
  /// status — a report is only "accepted" once a responder is dispatched
  /// to it (see ResponderAssignmentRepository.dispatchResponder, which
  /// writes straight to `accepted` from `pending`, skipping a separate
  /// accept step).
  void _openReport(ReportModel report) {
    showReportDetailDialog(
      context,
      report.reportID,
      allowTrackResponder: true,
      allowPrankFlag: true,
      allowFireTypeEdit: true,
    );
  }

  // ─── Available responders (view only) ───────────────────────────────────

  void _openAvailableResponders() {
    showAppDialog<void>(
      context: context,
      builder: (_) => const AvailableRespondersDialog(),
    );
  }

  // ─── Go to pin ──────────────────────────────────────────────────────────

  /// Selects the incident (the map flies to it and highlights the pin; the
  /// table highlights the row) and scrolls the page up so the map is
  /// actually on screen.
  void _focusOnMap(ReportModel report) {
    ref.read(selectedIncidentProvider.notifier).focus(report);

    final mapContext = _mapKey.currentContext;
    if (mapContext != null) {
      Scrollable.ensureVisible(
        mapContext,
        duration: const Duration(milliseconds: 350),
        curve: Curves.easeInOut,
      );
    }
  }

  // ─── Map section ────────────────────────────────────────────────────────

  /// The inline map's height: about 60% of the window, kept between 440 and
  /// 720px, so it is much larger than the old fixed 300px on a normal screen
  /// but never swallows the whole page. "Full Map" is for more than this.
  double _mapHeight(BuildContext context) =>
      (MediaQuery.sizeOf(context).height * 0.6).clamp(440.0, 720.0);

  void _openFullMap(CameraPosition? camera) {
    showFullMapDialog(
      context,
      initialCamera: camera,
      onReportTap: _openReport,
    );
  }

  Widget _buildMapSection(List<ReportModel> activeReports) {
    return _SectionCard(
      key: _mapKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 16, 16),
            child: Row(
              children: [
                // Live indicator dot
                Container(
                  width: 10,
                  height: 10,
                  decoration: const BoxDecoration(
                    color: AppColors.priorityHigh,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 8),

                const Text(
                  'Live Incident Map',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: AppColors.text1,
                  ),
                ),
              ],
            ),
          ),

          const Divider(height: 1, color: AppColors.border),

          // Marker tap only *views* the report; it does not change status.
          // Accepting is reserved for the deliberate View button in the table.
          MapWidget(
            reports: activeReports,
            trackResponders: true,
            height: _mapHeight(context),
            onToggleFullScreen: _openFullMap,
            onReportTap: (report) {
              showReportDetailDialog(
                context,
                report.reportID,
                allowTrackResponder: true,
                allowPrankFlag: true,
                allowFireTypeEdit: true,
              );
            },
          ),
        ],
      ),
    );
  }
}

// ─── Local sub-widget ──────────────────────────────────────────────────────

class _SectionCard extends StatelessWidget {
  final Widget child;

  const _SectionCard({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: panelDecoration(context, radius: 12),
      child: child,
    );
  }
}

// ─── Density legend ────────────────────────────────────────────────────────

/// Explains the row colours: how many reports are within 100 m of each other.
class _DensityLegend extends StatelessWidget {
  const _DensityLegend();

  @override
  Widget build(BuildContext context) {
    Widget swatch(Color color, String label) => Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 10,
              height: 10,
              decoration: BoxDecoration(
                color: color,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(width: 6),
            Text(
              label,
              style: const TextStyle(fontSize: 12, color: AppColors.text2),
            ),
          ],
        );

    return Wrap(
      spacing: 16,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        const Text(
          'Reports within 100 m:',
          style: TextStyle(fontSize: 12, color: AppColors.text3),
        ),
        swatch(AppColors.warning, '3 to 5'),
        swatch(AppColors.urgent, 'More than 5 (pulsing)'),
      ],
    );
  }
}
