import 'package:flutter/material.dart';
import '/services/clock/app_clock.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/utils/app_colors.dart';
import '/utils/report_priority_style.dart';
import '/models/report_model.dart';
import '/viewmodels/reports_viewmodel.dart';
import '/viewmodels/report_pagination_viewmodel.dart';
import '/viewmodels/report_filter_viewmodel.dart';
import '/viewmodels/report_export_viewmodel.dart';
import '/providers/report_export_provider.dart';
import '/providers/police_dispatcher_provider.dart';
import '/services/pdf/report_pdf_service.dart';
import '/state/report_state.dart';
import '/state/report_filter_state.dart';
import '/widgets/reports/paginated_reports_table.dart';
import '/widgets/reports/police_report_filters.dart';
import '/widgets/reports/fire_report_filters.dart';
import '/providers/fire_dispatcher_provider.dart';
import '/widgets/reports/report_detail_dialog.dart';
import '/widgets/reports/responder_tracking_dialog.dart';

import '/enum/report_status.dart';
import '/enum/report_priority.dart';
import '/enum/report_type.dart';
import '/widgets/common/dashboard_stat_card.dart';
import '/utils/glass_dashboard_theme.dart';
import '/widgets/glass/glass_dropdown.dart';
import '/utils/glass_theme.dart';

class ReportsView extends ConsumerStatefulWidget {
  const ReportsView({super.key});

  @override
  ConsumerState<ReportsView> createState() => _ReportsViewState();
}

class _ReportsViewState extends ConsumerState<ReportsView> {
  final _searchController = TextEditingController();

  @override
  void initState() {
    super.initState();

    Future.microtask(() {
      if (!mounted) return;
      ref.read(reportProvider.notifier).watchReports();
    });
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(reportProvider);
    final filter = ref.watch(reportsFilterProvider);
    final filteredReports = ref.watch(allReportsProvider);
    final page = ref.watch(allReportsPageProvider);

    // Keep the text field in sync when Reset Filters clears searchQuery
    // externally (avoids clobbering the cursor while the user is typing).
    if (_searchController.text != filter.searchQuery) {
      _searchController.text = filter.searchQuery;
      _searchController.selection = TextSelection.collapsed(
        offset: _searchController.text.length,
      );
    }

    return SingleChildScrollView(
      padding: const EdgeInsets.all(28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildFilters(context, filter),
          const SizedBox(height: 20),
          _buildSummaryCards(filteredReports),
          const SizedBox(height: 16),
          _buildExportBar(filteredReports),
          const SizedBox(height: 24),
          _buildReportsTable(state, page),
        ],
      ),
    );
  }

  //--------------------------------------------------------------------------
  // FILTERS
  //--------------------------------------------------------------------------

  Widget _buildFilters(BuildContext context, ReportFilterState filter) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: panelDecoration(context, radius: 12),
      child: Wrap(
        spacing: 12,
        runSpacing: 12,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          SizedBox(
            width: 260,
            child: TextField(
              controller: _searchController,
              decoration: InputDecoration(
                hintText: 'Search reports...',
                prefixIcon: const Icon(Icons.search),
                isDense: true,
              ),
              onChanged: (value) {
                ref.read(reportsFilterProvider.notifier).search(value);
                ref.read(allReportsPaginationProvider.notifier).firstPage();
              },
            ),
          ),

          GlassDropdown<ReportStatus?>(
            value: filter.selectedStatus,
            hint: 'Status',
            items: [
              const DropdownMenuItem(
                value: null,
                child: Text('All Statuses'),
              ),
              ...ReportStatus.values.map(
                (status) => DropdownMenuItem(
                  value: status,
                  child: Text(_statusLabel(status)),
                ),
              ),
            ],
            onChanged: (status) {
              ref.read(reportsFilterProvider.notifier).filterByStatus(status);
              ref.read(allReportsPaginationProvider.notifier).firstPage();
            },
          ),

          GlassDropdown<ReportPriorityEnum?>(
            value: filter.selectedPriority,
            hint: 'Priority',
            items: [
              const DropdownMenuItem(
                value: null,
                child: Text('All Priorities'),
              ),
              ...ReportPriorityEnum.values.map(
                (priority) => DropdownMenuItem(
                  value: priority,
                  child: Text(priorityLabel(priority)),
                ),
              ),
            ],
            onChanged: (priority) {
              ref
                  .read(reportsFilterProvider.notifier)
                  .filterByPriority(priority);
              ref.read(allReportsPaginationProvider.notifier).firstPage();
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
              ref.read(reportsFilterProvider.notifier).filterByReportType(type);
              ref.read(allReportsPaginationProvider.notifier).firstPage();
            },
          ),

          if (ref.watch(isPoliceDispatcherProvider))
            PoliceReportFilters(
              filterProvider: reportsFilterProvider,
              onChanged:
                  ref.read(allReportsPaginationProvider.notifier).firstPage,
            ),

          if (ref.watch(isFireDispatcherProvider))
            FireReportFilters(
              filterProvider: reportsFilterProvider,
              onChanged:
                  ref.read(allReportsPaginationProvider.notifier).firstPage,
            ),

          OutlinedButton.icon(
            onPressed: () => _pickDateRange(context, filter),
            icon: const Icon(Icons.calendar_today_outlined, size: 16),
            label: Text(_dateRangeLabel(filter)),
          ),

          OutlinedButton.icon(
            onPressed: () {
              ref.read(reportsFilterProvider.notifier).clearFilters();
              ref.read(allReportsPaginationProvider.notifier).firstPage();
            },
            icon: const Icon(Icons.filter_alt_off_outlined, size: 16),
            label: const Text('Reset Filters'),
          ),
        ],
      ),
    );
  }

  Future<void> _pickDateRange(
    BuildContext context,
    ReportFilterState filter,
  ) async {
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

    ref.read(reportsFilterProvider.notifier).filterByDateRange(
          picked.start,
          picked.end,
        );
    ref.read(allReportsPaginationProvider.notifier).firstPage();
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
      case ReportStatus.cancelled:
        return 'Cancelled';
    }
  }

  //--------------------------------------------------------------------------
  // SUMMARY CARDS (reflect the active filters)
  //--------------------------------------------------------------------------

  Widget _buildSummaryCards(List<ReportModel> reports) {
    int count(bool Function(ReportModel) test) => reports.where(test).length;

    return DashboardStatRow(
      cards: [
        DashboardStatCard(
          icon: Icons.assignment_outlined,
          iconBg: AppColors.rowHover,
          iconColor: AppColors.slateLight,
          value: '${reports.length}',
          label: 'Total Reports',
          note: 'Matching the filters',
        ),
        DashboardStatCard(
          icon: Icons.monitor_heart_outlined,
          iconBg: AppColors.activeBg,
          iconColor: AppColors.active,
          value: '${count((r) => r.status != ReportStatus.resolved)}',
          label: 'Active',
          note: 'Not yet resolved',
        ),
        DashboardStatCard(
          icon: Icons.check_circle_outline,
          iconBg: AppColors.successBg,
          iconColor: AppColors.success,
          value: '${count((r) => r.status == ReportStatus.resolved)}',
          label: 'Resolved',
          note: 'Ready to export',
        ),
        DashboardStatCard(
          icon: Icons.pending_actions,
          iconBg: AppColors.urgentBg,
          iconColor: AppColors.urgent,
          value: '${count((r) => r.status == ReportStatus.pending)}',
          label: 'Pending',
          note: 'Awaiting dispatch',
        ),
      ],
    );
  }

  //--------------------------------------------------------------------------
  // BULK PDF EXPORT (resolved reports only)
  //--------------------------------------------------------------------------

  Future<void> _exportSelected() async {
    final messenger = ScaffoldMessenger.of(context);

    void show(String message, {required bool error}) {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(message),
            backgroundColor: error ? Colors.red : Colors.green,
            behavior: SnackBarBehavior.floating,
            duration: Duration(seconds: error ? 7 : 3),
          ),
        );
    }

    try {
      final count =
          await ref.read(reportExportProvider.notifier).exportSelected();

      if (count == 0) return;

      show(
        'Exported $count report${count == 1 ? '' : 's'} to one PDF. '
        'Check your downloads.',
        error: false,
      );
    } on ReportPdfException catch (e) {
      debugPrint('Bulk PDF export failed at "${e.stage.name}": ${e.cause}');
      show(e.userMessage, error: true);
    } on StateError catch (e) {
      show(e.message, error: true);
    } catch (e) {
      show('Failed to export the PDF: $e', error: true);
    }
  }

  Widget _buildExportBar(List<ReportModel> filteredReports) {
    final export = ref.watch(reportExportProvider);
    final exportVm = ref.read(reportExportProvider.notifier);

    final resolvedIds = [
      for (final r in filteredReports)
        if (ReportExportViewModel.isSelectable(r)) r.reportID,
    ];
    final selected = export.selectedIds.length;
    final overLimit = selected > ReportExportViewModel.maxPerExport;
    final allResolvedSelected = resolvedIds.isNotEmpty &&
        resolvedIds.every(export.selectedIds.contains);

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
      decoration: panelDecoration(
        context,
        radius: 12,
        legacyColor: selected > 0 ? AppColors.brand.withAlpha(12) : Colors.white,
        glassTint: selected > 0
            ? GlassColors.themeRed.withValues(alpha: 0.07)
            : null,
      ),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 12,
        runSpacing: 8,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.picture_as_pdf_outlined,
                size: 18,
                color: AppColors.text2,
              ),
              const SizedBox(width: 8),
              Text(
                selected == 0
                    ? 'Tick resolved reports to export them together as one PDF'
                    : '$selected resolved report${selected == 1 ? '' : 's'} '
                        'selected${overLimit ? ' (max ${ReportExportViewModel.maxPerExport} per PDF)' : ''}',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: selected == 0 ? FontWeight.w400 : FontWeight.w600,
                  color: overLimit ? AppColors.error : AppColors.text1,
                ),
              ),
            ],
          ),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              TextButton(
                onPressed: resolvedIds.isEmpty || allResolvedSelected
                    ? null
                    : () => exportVm.setSelected(resolvedIds, true),
                child: Text('Select all resolved (${resolvedIds.length})'),
              ),
              TextButton(
                onPressed: selected == 0 ? null : exportVm.clear,
                child: const Text('Clear selection'),
              ),
              ElevatedButton.icon(
                onPressed: selected == 0 || overLimit || export.isExporting
                    ? null
                    : _exportSelected,
                icon: export.isExporting
                    ? const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Icon(Icons.download_outlined, size: 18),
                label: Text(
                  export.isExporting
                      ? 'Exporting...'
                      : (selected == 0
                          ? 'Export PDF'
                          : 'Export PDF ($selected)'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  //--------------------------------------------------------------------------
  // TABLE
  //--------------------------------------------------------------------------

  Widget _buildReportsTable(ReportState state, ReportPage page) {
    final pagination = ref.read(allReportsPaginationProvider.notifier);
    final exportState = ref.watch(reportExportProvider);
    final exportVm = ref.read(reportExportProvider.notifier);

    return PaginatedReportsTable(
      title: 'Received Reports',
      page: page,
      isLoading: state.isLoading,
      errorMessage: state.errorMessage,
      emptyTitle: 'No reports available',
      emptySubtitle: 'Reports from the database will appear here.',
      onView: (report) => showReportDetailDialog(
        context,
        report.reportID,
        allowDispatch: false,
        allowPriorityEdit: false,
        allowExportPdf: true,
        allowTrackResponder: true,
        allowPrankFlag: true,
        allowReopen: true,
      ),
      onTrack: (report) =>
          showResponderTrackingDialog(context, report.reportID),
      selectedIds: exportState.selectedIds,
      isSelectable: ReportExportViewModel.isSelectable,
      onSelectChanged: (report, selected) =>
          exportVm.setSelected([report.reportID], selected),
      onSelectPage: (selected) => exportVm.setSelected(
        [
          for (final r in page.items)
            if (ReportExportViewModel.isSelectable(r)) r.reportID,
        ],
        selected,
      ),
      onPrevious: pagination.previous,
      onNext: pagination.next,
    );
  }
}