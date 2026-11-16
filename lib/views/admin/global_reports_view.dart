import 'package:flutter/material.dart';
import '/services/clock/app_clock.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/enum/emergency_type.dart';
import '/enum/report_priority.dart';
import '/enum/report_status.dart';
import '/providers/admin/global_report_provider.dart';
import '/services/pdf/report_pdf_service.dart';
import '/viewmodels/admin/global_reports_export_viewmodel.dart';
import '/state/admin/global_reports_state.dart';
import '/utils/admin/department_style.dart';
import '/utils/admin/report_status_style.dart';
import '/utils/app_colors.dart';
import '/utils/report_priority_style.dart';
import '/widgets/admin/global_reports_table.dart';
import '/widgets/admin/reroute_responses_dialog.dart';
import '/widgets/reports/police_filter_controls.dart';
import '/widgets/reports/fire_report_filters.dart';
import '/widgets/common/responsive_card_row.dart';
import '/widgets/reports/report_summary_card.dart';

/// Super Admin Reports tab. Laid out exactly like the dispatcher Reports
/// tab (filter bar, four summary cards, Received Reports table); the only
/// additions are the Department filter and column, because this view spans
/// every department.
class GlobalReportsView extends ConsumerStatefulWidget {
  /// Lets the shell jump to the map when a report's "Show on map" is used.
  final void Function(String reportId)? onShowOnMap;

  const GlobalReportsView({super.key, this.onShowOnMap});

  @override
  ConsumerState<GlobalReportsView> createState() => _GlobalReportsViewState();
}

class _GlobalReportsViewState extends ConsumerState<GlobalReportsView> {
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _pickRange(GlobalReportsState f) async {
    final now = AppClock.now();

    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(now.year - 5),
      lastDate: DateTime(now.year + 1),
      initialDateRange: (f.start != null && f.end != null)
          ? DateTimeRange(start: f.start!, end: f.end!)
          : null,
    );

    if (picked == null || !mounted) return;

    ref
        .read(globalReportsViewModelProvider.notifier)
        .filterByDateRange(picked.start, picked.end);
  }

  String _formatDate(DateTime d) => '${d.month}/${d.day}/${d.year}';

  String _dateRangeLabel(GlobalReportsState f) {
    final start = f.start;
    final end = f.end;

    if (start == null || end == null) return 'Date';

    return '${_formatDate(start)} – ${_formatDate(end)}';
  }

  @override
  Widget build(BuildContext context) {
    final f = ref.watch(globalReportsViewModelProvider);
    final vm = ref.read(globalReportsViewModelProvider.notifier);
    final counts = ref.watch(globalReportCountsProvider);

    // Keep the box in sync when Reset clears the query from outside.
    if (_search.text != f.query) {
      _search.text = f.query;
      _search.selection = TextSelection.collapsed(offset: _search.text.length);
    }

    return SingleChildScrollView(
      padding: const EdgeInsets.all(28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const _UnroutedBanner(),
          const _BulkExportHeader(),
          const SizedBox(height: 14),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AppColors.border),
            ),
            child: Wrap(
              spacing: 12,
              runSpacing: 12,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                SizedBox(
                  width: 260,
                  child: TextField(
                    controller: _search,
                    onChanged: vm.search,
                    decoration: InputDecoration(
                      hintText: 'Search reports...',
                      prefixIcon: const Icon(Icons.search),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                      isDense: true,
                    ),
                  ),
                ),
                DropdownButton<EmergencyType?>(
                  value: f.department,
                  hint: const Text('Department'),
                  items: [
                    const DropdownMenuItem(
                      value: null,
                      child: Text('All Departments'),
                    ),
                    for (final d in EmergencyType.values)
                      DropdownMenuItem(value: d, child: Text(d.label)),
                  ],
                  onChanged: vm.filterByDepartment,
                ),
                // Only for Police: Emergency / Non-Emergency, and under
                // Non-Emergency the Concern Type dropdown.
                if (f.department == EmergencyType.police)
                  PoliceFilterControls(
                    emergencyFilter: f.emergencyFilter,
                    concernType: f.policeConcernType,
                    onEmergencyChanged: vm.filterByEmergency,
                    onConcernTypeChanged: vm.filterByPoliceConcernType,
                  ),
                // Only for Fire: the Fire Type dropdown.
                if (f.department == EmergencyType.fire)
                  FireTypeFilterControls(
                    fireType: f.fireType,
                    onFireTypeChanged: vm.filterByFireType,
                  ),
                DropdownButton<ReportStatus?>(
                  value: f.status,
                  hint: const Text('Status'),
                  items: [
                    const DropdownMenuItem(
                      value: null,
                      child: Text('All Statuses'),
                    ),
                    for (final s in ReportStatus.values)
                      DropdownMenuItem(value: s, child: Text(statusLabel(s))),
                  ],
                  onChanged: vm.filterByStatus,
                ),
                DropdownButton<ReportPriorityEnum?>(
                  value: f.priority,
                  hint: const Text('Priority'),
                  items: [
                    const DropdownMenuItem(
                      value: null,
                      child: Text('All Priorities'),
                    ),
                    for (final p in ReportPriorityEnum.values)
                      DropdownMenuItem(value: p, child: Text(priorityLabel(p))),
                  ],
                  onChanged: vm.filterByPriority,
                ),
                OutlinedButton.icon(
                  onPressed: () => _pickRange(f),
                  icon: const Icon(Icons.calendar_today_outlined, size: 16),
                  label: Text(_dateRangeLabel(f)),
                ),
                OutlinedButton.icon(
                  onPressed: vm.clearFilters,
                  icon: const Icon(Icons.filter_alt_off_outlined, size: 16),
                  label: const Text('Reset Filters'),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          ResponsiveCardRow(
            minCardWidth: 180,
            children: [
              ReportSummaryCard(
                title: 'Total Reports',
                value: '${counts.total}',
                icon: Icons.assignment_outlined,
              ),
              ReportSummaryCard(
                title: 'Active',
                value: '${counts.active}',
                icon: Icons.monitor_heart,
              ),
              ReportSummaryCard(
                title: 'Resolved',
                value: '${counts.resolved}',
                icon: Icons.check_circle_outline,
              ),
              ReportSummaryCard(
                title: 'Pending',
                value: '${counts.pending}',
                icon: Icons.pending_actions,
              ),
            ],
          ),
          const SizedBox(height: 24),
          GlobalReportsTable(onShowOnMap: widget.onShowOnMap),
        ],
      ),
    );
  }
}

/// Header of the All Reports tab: bulk PDF export, same rules as the
/// dispatcher's. Only RESOLVED reports can be ticked, and at least one must
/// be ticked before Export is enabled.
class _BulkExportHeader extends ConsumerStatefulWidget {
  const _BulkExportHeader();

  @override
  ConsumerState<_BulkExportHeader> createState() => _BulkExportHeaderState();
}

class _BulkExportHeaderState extends ConsumerState<_BulkExportHeader> {
  Future<void> _run() async {
    final messenger = ScaffoldMessenger.of(context);
    final vm = ref.read(globalReportsExportProvider.notifier);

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
      final count = await vm.exportPdf();

      if (count == 0) return;

      show(
        'Exported $count report${count == 1 ? '' : 's'} as one PDF. '
        'Check your downloads.',
        error: false,
      );
    } on ReportPdfException catch (e) {
      debugPrint('Bulk PDF export failed at "${e.stage.name}": ${e.cause}');
      show(e.userMessage, error: true);
    } on StateError catch (e) {
      show(e.message, error: true);
    } catch (e) {
      show('Failed to export: $e', error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final export = ref.watch(globalReportsExportProvider);
    final exportVm = ref.read(globalReportsExportProvider.notifier);
    final filtered = ref.watch(filteredGlobalReportsProvider);

    final resolvedIds = [
      for (final r in filtered)
        if (GlobalReportsExportViewModel.isSelectable(r)) r.reportID,
    ];
    final selected = export.selectedIds.length;
    final overLimit = selected > GlobalReportsExportViewModel.maxPdfReports;
    final allResolvedSelected = resolvedIds.isNotEmpty &&
        resolvedIds.every(export.selectedIds.contains);

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
      decoration: BoxDecoration(
        color: selected > 0 ? AppColors.brand.withAlpha(12) : Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.border),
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
                        'selected'
                        '${overLimit ? ' (max ${GlobalReportsExportViewModel.maxPdfReports} per PDF)' : ''}',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: selected == 0 ? FontWeight.w400 : FontWeight.w600,
                  color: AppColors.text1,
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
                    : exportVm.selectAllResolved,
                child: Text('Select all resolved (${resolvedIds.length})'),
              ),
              TextButton(
                onPressed: selected == 0 ? null : exportVm.clear,
                child: const Text('Clear selection'),
              ),
              ElevatedButton.icon(
                onPressed: selected == 0 || overLimit || export.isExporting
                    ? null
                    : _run,
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.brand,
                  foregroundColor: Colors.white,
                ),
                icon: export.isExporting
                    ? const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Icon(Icons.picture_as_pdf_outlined, size: 18),
                label: Text(
                  export.isExporting
                      ? 'Exporting...'
                      : (selected == 0
                          ? 'Bulk Export PDF'
                          : 'Bulk Export PDF ($selected)'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Shown only while some response has no station (see unroutedReportsProvider)
/// and opens the re-route dialog.
class _UnroutedBanner extends ConsumerWidget {
  const _UnroutedBanner();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final count = ref
        .watch(unroutedReportsProvider)
        .fold<int>(0, (sum, r) => sum + r.unroutedResponses.length);

    if (count == 0) return const SizedBox.shrink();

    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: const Color(0xFFFFF4E5),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Colors.orange),
      ),
      child: Row(
        children: [
          const Icon(Icons.alt_route, color: Colors.orange),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              count == 1
                  ? '1 service response has no station and can\'t be seen by '
                      'any dispatcher.'
                  : '$count service responses have no station and can\'t be '
                      'seen by any dispatcher.',
              style: const TextStyle(fontSize: 13),
            ),
          ),
          TextButton(
            onPressed: () => showRerouteResponsesDialog(context),
            child: const Text('Re-route'),
          ),
        ],
      ),
    );
  }
}
