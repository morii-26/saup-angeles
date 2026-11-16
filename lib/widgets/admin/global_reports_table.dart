import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/viewmodels/admin/global_reports_export_viewmodel.dart';
import '/providers/admin/global_report_provider.dart';
import '/widgets/reports/paginated_reports_table.dart';
import 'admin_report_detail_dialog.dart';

/// The Super Admin's all-departments reports table. It is the dispatcher
/// Reports table (same columns, badges, 10-per-page footer and detail
/// dialog) fed from the global stream, plus a Department column.
class GlobalReportsTable extends ConsumerWidget {
  /// Called when a report's "Show on map" is wanted.
  final void Function(String reportId)? onShowOnMap;

  const GlobalReportsTable({super.key, this.onShowOnMap});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final stream = ref.watch(globalReportsProvider);
    final page = ref.watch(globalReportsPageProvider);
    final names = ref.watch(reporterNamesProvider);
    final vm = ref.read(globalReportsViewModelProvider.notifier);
    final exportState = ref.watch(globalReportsExportProvider);
    final exportVm = ref.read(globalReportsExportProvider.notifier);

    return PaginatedReportsTable(
      title: 'Received Reports',
      page: page,
      isLoading: stream.isLoading && !stream.hasValue,
      errorMessage: stream.hasError && !stream.hasValue
          ? 'Could not load reports. Check your Firestore rules.'
          : null,
      emptyTitle: 'No reports available',
      emptySubtitle: 'Reports from the database will appear here.',
      reporterNames: names,
      showConcernType: true,
      showDepartment: true,
      onView: (report) => showAdminReportDetailDialog(
        context,
        report.reportID,
        onShowOnMap: onShowOnMap == null
            ? null
            : () => onShowOnMap!(report.reportID),
      ),
      // Bulk Export: only resolved reports can be ticked (like the
      // dispatcher's table); the header checkbox ticks the resolved ones on
      // the page.
      selectedIds: exportState.selectedIds,
      isSelectable: GlobalReportsExportViewModel.isSelectable,
      onSelectChanged: (report, selected) =>
          exportVm.setSelected([report.reportID], selected),
      onSelectPage: (selected) => exportVm.setSelected(
        [
          for (final r in page.items)
            if (GlobalReportsExportViewModel.isSelectable(r)) r.reportID,
        ],
        selected,
      ),
      onPrevious: vm.previous,
      onNext: vm.next,
    );
  }
}
