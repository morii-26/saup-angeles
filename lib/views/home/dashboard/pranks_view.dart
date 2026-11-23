import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/models/report_model.dart';
import '/providers/prank_cases_provider.dart';
import '/utils/app_colors.dart';
import '/viewmodels/report_pagination_viewmodel.dart' show ReportPage;
import '/viewmodels/reports_viewmodel.dart';
import '/widgets/reports/paginated_reports_table.dart';
import '/widgets/reports/report_detail_dialog.dart';

/// Dispatcher "Pranks" tab.
///
/// Top table: the reports flagged as pranks. Under it: the other reports
/// their senders still have `pending`, so the dispatcher sees everything the
/// sender has waiting at a glance. Both tables are read-only lists; "View"
/// opens the usual report dialog.
class PranksView extends ConsumerStatefulWidget {
  const PranksView({super.key});

  @override
  ConsumerState<PranksView> createState() => _PranksViewState();
}

class _PranksViewState extends ConsumerState<PranksView> {
  @override
  void initState() {
    super.initState();

    // Same as Live Incidents / Reports: make sure the station stream is on
    // when this tab is the first one opened.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;

      ref.read(reportProvider.notifier).watchReports();
    });
  }

  /// A page that holds the whole list: these tables are short and unpaged.
  ReportPage _all(List<ReportModel> items) => ReportPage(
        items: items,
        currentPage: 0,
        totalPages: 1,
        totalItems: items.length,
        startIndex: items.isEmpty ? 0 : 1,
        endIndex: items.length,
      );

  void _open(ReportModel report) {
    showReportDetailDialog(
      context,
      report.reportID,
      allowDispatch: false,
      allowPriorityEdit: false,
      allowPrankFlag: true,
      // Held reports (suspended / banned sender) are not in the default
      // lookup, so the dialog would say "Report On Hold". Look in both lists.
      reportSource: (ref) => stationReportById(ref, report.reportID),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(reportProvider);
    final cases = ref.watch(prankCasesProvider);

    return SingleChildScrollView(
      padding: const EdgeInsets.all(28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const _PranksIntro(),
          const SizedBox(height: 20),

          // Flagged reports: the focus of this tab, so they come first and
          // carry a red accent.
          _Accent(
            color: AppColors.priorityHigh,
            child: PaginatedReportsTable(
              title: 'Prank-flagged reports',
              page: _all(cases.flagged),
              isLoading: state.isLoading,
              errorMessage: state.errorMessage,
              emptyTitle: 'No prank-flagged reports',
              emptySubtitle: 'Reports flagged as pranks will appear here.',
              showPagination: false,
              headerAction: _CountChip(
                count: cases.flagged.length,
                color: AppColors.priorityHigh,
              ),
              onView: _open,
            ),
          ),

          const SizedBox(height: 28),

          PaginatedReportsTable(
            title: 'Other pending reports from the same senders',
            page: _all(cases.relatedPending),
            isLoading: state.isLoading,
            errorMessage: state.errorMessage,
            emptyTitle: 'No other pending reports',
            emptySubtitle:
                'Pending reports from a flagged sender will appear here.',
            showPagination: false,
            headerAction: _CountChip(
              count: cases.relatedPending.length,
              color: AppColors.text2,
            ),
            onView: _open,
          ),
        ],
      ),
    );
  }
}

class _PranksIntro extends StatelessWidget {
  const _PranksIntro();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.priorityHighBg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.priorityHigh.withAlpha(60)),
      ),
      child: const Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.flag_outlined, size: 20, color: AppColors.priorityHigh),
          SizedBox(width: 10),
          Expanded(
            child: Text(
              'Reports flagged as pranks are listed first. Below them are the '
              'other reports the same senders still have pending, so you can '
              'see everything they have waiting in one place.',
              style: TextStyle(fontSize: 13.5, height: 1.45, color: AppColors.text1),
            ),
          ),
        ],
      ),
    );
  }
}

/// Red left edge on a panel.
class _Accent extends StatelessWidget {
  final Color color;
  final Widget child;

  const _Accent({required this.color, required this.child});

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        border: Border(left: BorderSide(color: color, width: 4)),
      ),
      child: child,
    );
  }
}

class _CountChip extends StatelessWidget {
  final int count;
  final Color color;

  const _CountChip({required this.count, required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
      decoration: BoxDecoration(
        color: color.withAlpha(24),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        '$count',
        style: TextStyle(
          fontSize: 12.5,
          fontWeight: FontWeight.w700,
          color: color,
        ),
      ),
    );
  }
}
