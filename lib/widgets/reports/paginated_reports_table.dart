import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/enum/emergency_type.dart';
import '/enum/report_priority.dart';
import '/models/report_model.dart';
import '/providers/auth_provider.dart';
import '/providers/report_proximity_provider.dart';
import '/utils/duplicate_report_finder.dart';
import '/utils/report_proximity.dart';
import '/utils/app_colors.dart';
import '/utils/report_created_format.dart';
import '/utils/report_priority_style.dart';
import '/viewmodels/report_pagination_viewmodel.dart';
import '/viewmodels/reports_viewmodel.dart';
import '/widgets/admin/department_chip.dart';
import '/widgets/reports/report_detail_dialog.dart';
import '/utils/glass_dashboard_theme.dart';

/// The Reporter / Reference / Created / Description / Report Type /
/// (Concern Type) / Priority / Action table with Previous/Next pagination. Shared by the Live Incidents
/// and Reports views so they always look and behave the same; each view
/// only supplies the page of reports, the copy, and what "View" does.
///
/// Compact layout: the (police-only) Concern Type is a second line under
/// Report Type rather than a column of its own, and the Agency column is
/// Super Admin only (a dispatcher's reports all belong to their own agency;
/// it is shown as "Assigned Agency" in the report dialog). The underlying
/// Firestore query is already scoped by department (see
/// FirestoreReportRepository), so within a single dispatcher's session the
/// concern line is either always relevant or never relevant, never mixed.
///
/// [onFocusOnMap] is optional: when provided (Live Incidents), each row gets
/// a "Go to pin" button and the Action column widens to fit it. The Reports
/// tab doesn't pass it, so its table is unchanged.
///
/// [onTrack] is optional too: when provided, rows whose report is trackable
/// (ReportModel.isResponderTrackable: responder assigned, dispatched or on
/// scene) get a "Track responder" button. Other rows keep an empty slot of
/// the same width so the View buttons stay aligned down the column.
class PaginatedReportsTable extends ConsumerWidget {
  final String title;
  final ReportPage page;
  final bool isLoading;
  final String? errorMessage;
  final String emptyTitle;
  final String emptySubtitle;
  final ValueChanged<ReportModel> onView;
  final ValueChanged<ReportModel>? onFocusOnMap;
  final ValueChanged<ReportModel>? onTrack;
  final String? selectedReportId;

  /// Live Incidents only: colours each row by how many different people
  /// reported the same kind of incident within 300 m in the last hour (the
  /// server's `nearbyReportCount`, see reportProximityProvider), and pulses
  /// rows where more than 5 people did.
  final bool showProximity;

  /// Optional widget on the right of the title (e.g. a "View All" link).
  final Widget? headerAction;

  /// When false the Previous/Next footer is omitted (e.g. the dashboard
  /// home table, which only shows the latest few rows).
  final bool showPagination;
  final VoidCallback? onPrevious;
  final VoidCallback? onNext;

  /// Super Admin only: reporter full names keyed by userID. When given, rows
  /// read names from here instead of the dispatcher's ReportViewModel.
  final Map<String, String>? reporterNames;

  /// Overrides the "police dispatchers only" Concern Type rule. The Super
  /// Admin sees every department at once, so it passes true (non-police
  /// rows show a dash).
  final bool? showConcernType;

  /// Super Admin only: adds Department and Agency columns (every department
  /// and agency is mixed together).
  final bool showDepartment;

  /// Bulk selection (Reports tab). A non-null [selectedIds] adds a checkbox
  /// column; only rows where [isSelectable] is true get a checkbox.
  final Set<String>? selectedIds;
  final bool Function(ReportModel report)? isSelectable;
  final void Function(ReportModel report, bool selected)? onSelectChanged;

  /// Header checkbox: select / deselect every selectable row on this page.
  final ValueChanged<bool>? onSelectPage;

  const PaginatedReportsTable({
    super.key,
    required this.title,
    required this.page,
    required this.isLoading,
    required this.errorMessage,
    required this.emptyTitle,
    required this.emptySubtitle,
    required this.onView,
    this.onFocusOnMap,
    this.onTrack,
    this.selectedReportId,
    this.showProximity = false,
    this.headerAction,
    this.showPagination = true,
    this.onPrevious,
    this.onNext,
    this.reporterNames,
    this.showConcernType,
    this.showDepartment = false,
    this.selectedIds,
    this.isSelectable,
    this.onSelectChanged,
    this.onSelectPage,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hasAny = page.totalItems > 0;

    // Watched unconditionally (not only when showConcernType is null) so the
    // provider subscription never changes between builds. `== true` makes the
    // result a plain, non-nullable bool whatever the select() infers.
    final dispatcherIsPolice = ref.watch(
      currentDispatcherProvider.select(
        (dispatcher) => dispatcher?.department == EmergencyType.police,
      ),
    );
    final bool concernColumn = showConcernType ?? (dispatcherIsPolice == true);

    // Action column = [Go to pin][Track][View], every part a fixed slot, with
    // View always the rightmost. The header label is centred over the View
    // slot (see leadingInset below), so it sits squarely above the View
    // buttons on every row, whichever icons a row has.
    final actionWidth = _viewSlotWidth +
        (onFocusOnMap != null ? _pinSlotWidth : 0.0) +
        (onTrack != null ? _trackSlotWidth : 0.0);

    final chosen = selectedIds;
    final canSelect = chosen != null && isSelectable != null;
    final selectableOnPage = canSelect
        ? [for (final r in page.items) if (isSelectable!(r)) r]
        : const <ReportModel>[];
    final selectedOnPage =
        selectableOnPage.where((r) => chosen!.contains(r.reportID)).length;
    final allOnPageSelected =
        selectableOnPage.isNotEmpty && selectedOnPage == selectableOnPage.length;

    // The table is wider than a small window. Instead of squeezing the two
    // flexible columns down to nothing (which wraps their text one letter per
    // line), the header and rows get a minimum width and scroll sideways.
    final fixedWidth = _referenceWidth +
        _createdWidth +
        _reportTypeWidth +
        _unitWidth +
        _priorityWidth +
        actionWidth +
        (showDepartment ? _departmentWidth + _agencyWidth : 0) +
        (canSelect ? _selectColumnWidth : 0);
    final minTableWidth = 32 + // horizontal padding of header and rows
        fixedWidth +
        _minReporterWidth +
        _minDescriptionWidth;

    final columnHeader = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Row(
        children: [
          if (canSelect)
            SizedBox(
              width: _selectColumnWidth,
              child: Align(
                alignment: Alignment.centerLeft,
                child: Tooltip(
                  message: selectableOnPage.isEmpty
                      ? 'No resolved reports on this page to select'
                      : 'Select all resolved reports on this page',
                  child: Checkbox(
                    visualDensity: VisualDensity.compact,
                    tristate: true,
                    value: allOnPageSelected
                        ? true
                        : (selectedOnPage > 0 ? null : false),
                    onChanged: selectableOnPage.isEmpty
                        ? null
                        : (_) => onSelectPage?.call(!allOnPageSelected),
                  ),
                ),
              ),
            ),
          const _ColHeader('Reporter', flex: 2),
          const _FixedColHeader('Reference Number', width: _referenceWidth),
          const _FixedColHeader('Created', width: _createdWidth),
          const _ColHeader('Description', flex: 3),
          const _FixedColHeader('Report Type', width: _reportTypeWidth),
          if (showDepartment) ...const [
            _FixedColHeader('Department', width: _departmentWidth),
            _FixedColHeader('Agency', width: _agencyWidth),
          ],
          const _FixedColHeader('Assigned Unit', width: _unitWidth),
          const _FixedColHeader('Priority', width: _priorityWidth),
          // Centred over the View slot only (the icon slots to its left are
          // skipped by leadingInset): a TextButton has its own internal
          // padding, so a left- or right-aligned header would sit visibly off
          // from the "View" label.
          _FixedColHeader(
            'Action',
            width: actionWidth,
            alignment: Alignment.center,
            padRight: false,
            leadingInset: actionWidth - _viewSlotWidth,
          ),
        ],
      ),
    );

    return Container(
      decoration: panelDecoration(context, radius: 12),
      child: Column(
        children: [
          // Header
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
            child: Row(
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: AppColors.text1,
                  ),
                ),
                const Spacer(),
                if (headerAction != null) headerAction!,
              ],
            ),
          ),

          const Divider(height: 1, color: AppColors.border),

          // Column headers + rows share one horizontal scroller.
          _HorizontalTableScroll(
            minWidth: minTableWidth,
            child: Column(
              children: [
                ColoredBox(color: tableHeaderFill(context), child: columnHeader),
                const Divider(height: 1, color: AppColors.border),
                if (hasAny)
                  for (final report in page.items) ...[
                    _ReportRow(
                      report: report,
                      showConcernType: concernColumn,
                      showDepartment: showDepartment,
                      reporterNames: reporterNames,
                      showCheckbox: canSelect,
                      selectable: canSelect && isSelectable!(report),
                      checked: canSelect && chosen.contains(report.reportID),
                      onCheckChanged: onSelectChanged == null
                          ? null
                          : (value) => onSelectChanged!(report, value),
                      actionWidth: actionWidth,
                      isSelected: report.reportID == selectedReportId,
                      showProximity: showProximity,
                      onView: () => onView(report),
                      onFocusOnMap: onFocusOnMap == null
                          ? null
                          : () => onFocusOnMap!(report),
                      onTrack: onTrack == null ? null : () => onTrack!(report),
                    ),
                    const Divider(height: 1, color: AppColors.border),
                  ],
              ],
            ),
          ),

          // Loading
          if (isLoading && !hasAny)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 52),
              child: Center(child: CircularProgressIndicator()),
            )
          // Error
          else if (errorMessage != null && !hasAny)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 52),
              child: Center(
                child: Text(
                  errorMessage!,
                  style: const TextStyle(fontSize: 14, color: AppColors.text2),
                ),
              ),
            )
          // Empty
          else if (!hasAny)
            _EmptyState(title: emptyTitle, subtitle: emptySubtitle)
          // Pagination
          else if (showPagination)
            _PaginationFooter(
              page: page,
              onPrevious: onPrevious ?? () {},
              onNext: onNext ?? () {},
            ),
        ],
      ),
    );
  }
}

// ─── Column headers ────────────────────────────────────────────────────────

/// Column layout — the ONE place header cells and row cells get their
/// sizes from. Every cell (header or row) is its stated width *including* a
/// [_cellGap] of right padding, and there are no separate spacer boxes
/// between columns, so a header always sits exactly above its data.
const _cellGap = 12.0;
const _selectColumnWidth = 36.0;
const _referenceWidth = 150.0;
const _createdWidth = 112.0;
const _reportTypeWidth = 150.0;
const _departmentWidth = 120.0;
const _agencyWidth = 150.0;
const _unitWidth = 180.0;
const _priorityWidth = 96.0;

/// When the report was filed: the date on one line and the time under it, in
/// the viewer's local time. The full timestamp (with seconds) is the tooltip.
class _CreatedCell extends StatelessWidget {
  final DateTime createdAt;

  const _CreatedCell({required this.createdAt});

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: reportCreatedFull(createdAt),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            reportCreatedDate(createdAt),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 13, color: AppColors.text1),
          ),
          Text(
            reportCreatedTime(createdAt),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 11.5, color: AppColors.text2),
          ),
        ],
      ),
    );
  }
}

/// The primary responder, with the buddy-system partner (if any) on a second
/// line: "Juan Dela Cruz" / "& PO2 Pedro Santos". A dash when nobody is
/// assigned yet.
class _AssignedUnitCell extends StatelessWidget {
  final ReportModel report;

  const _AssignedUnitCell({required this.report});

  @override
  Widget build(BuildContext context) {
    if (report.assignedTo.isEmpty) {
      return const Text(
        '—',
        style: TextStyle(fontSize: 13, color: AppColors.text2),
      );
    }

    return Tooltip(
      message: report.assignedUnitLabel,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            report.assignedPrimaryLabel,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 13, color: AppColors.text1),
          ),
          if (report.assignedPartnerName.isNotEmpty)
            Text(
              '& ${report.assignedPartnerName}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 12, color: AppColors.text2),
            ),
        ],
      ),
    );
  }
}

/// Fixed slots of the Action column, left to right: "Go to pin" (Live
/// Incidents only), "Track responder" (when the view offers it), then View.
/// Fixed so the View buttons line up down the column and under the header.
const _pinSlotWidth = 40.0;
const _trackSlotWidth = 40.0;
const _viewSlotWidth = 72.0;

/// Smallest the two flexible columns may get before the table scrolls
/// sideways instead of squeezing them (kept in the 2:3 flex ratio).
// (Both include their [_cellGap] of right padding.)
const _minReporterWidth = 150.0;
const _minDescriptionWidth = 200.0;

/// Gives [child] at least [minWidth]: it fills the card when there is room
/// and scrolls horizontally (with a scrollbar) when there is not.
class _HorizontalTableScroll extends StatefulWidget {
  final double minWidth;
  final Widget child;

  const _HorizontalTableScroll({required this.minWidth, required this.child});

  @override
  State<_HorizontalTableScroll> createState() => _HorizontalTableScrollState();
}

class _HorizontalTableScrollState extends State<_HorizontalTableScroll> {
  final _controller = ScrollController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final available =
            constraints.hasBoundedWidth ? constraints.maxWidth : 0.0;

        return Scrollbar(
          controller: _controller,
          child: SingleChildScrollView(
            controller: _controller,
            scrollDirection: Axis.horizontal,
            child: SizedBox(
              width: max(available, widget.minWidth),
              child: widget.child,
            ),
          ),
        );
      },
    );
  }
}

const _headerStyle = TextStyle(
  fontSize: 10,
  fontWeight: FontWeight.w600,
  color: AppColors.text2,
  letterSpacing: 0.6,
);

class _ColHeader extends StatelessWidget {
  final String label;
  final int flex;

  const _ColHeader(this.label, {required this.flex});

  @override
  Widget build(BuildContext context) {
    return Expanded(
      flex: flex,
      child: Padding(
        padding: const EdgeInsets.only(right: _cellGap),
        child: Text(
          label.toUpperCase(),
          style: _headerStyle,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ),
    );
  }
}

class _FixedColHeader extends StatelessWidget {
  final String label;
  final double width;
  final Alignment alignment;

  /// Mirrors the row cells: text columns carry a right gap inside their
  /// width; the Action column (buttons) does not.
  final bool padRight;

  /// Space kept clear on the left of the label, so it can be centred over
  /// just the right-hand part of the column (the Action column's View slot).
  final double leadingInset;

  const _FixedColHeader(
    this.label, {
    required this.width,
    this.alignment = Alignment.centerLeft,
    this.padRight = true,
    this.leadingInset = 0,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: width,
      child: Padding(
        padding: EdgeInsets.only(
          left: leadingInset,
          right: padRight ? _cellGap : 0,
        ),
        child: Align(
          alignment: alignment,
          child: Text(
            label.toUpperCase(),
            style: _headerStyle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ),
    );
  }
}

// ─── Empty state ───────────────────────────────────────────────────────────

class _EmptyState extends StatelessWidget {
  final String title;
  final String subtitle;

  const _EmptyState({required this.title, required this.subtitle});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 52),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 52,
              height: 52,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: AppColors.dashBg,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppColors.border),
              ),
              child: const Icon(
                Icons.inbox_outlined,
                size: 26,
                color: AppColors.text3,
              ),
            ),
            const SizedBox(height: 12),
            Text(
              title,
              style: const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: AppColors.text2,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              subtitle,
              style: const TextStyle(fontSize: 12, color: AppColors.text3),
            ),
          ],
        ),
      ),
    );
  }
}

// ─── Pagination footer ─────────────────────────────────────────────────────

class _PaginationFooter extends StatelessWidget {
  final ReportPage page;
  final VoidCallback onPrevious;
  final VoidCallback onNext;

  const _PaginationFooter({
    required this.page,
    required this.onPrevious,
    required this.onNext,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Row(
        children: [
          Text(
            'Showing ${page.startIndex}–${page.endIndex} of ${page.totalItems}',
            style: const TextStyle(fontSize: 12, color: AppColors.text2),
          ),
          const Spacer(),
          OutlinedButton.icon(
            onPressed: page.hasPrevious ? onPrevious : null,
            icon: const Icon(Icons.chevron_left, size: 16),
            label: const Text('Previous'),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Text(
              'Page ${page.currentPage + 1} of ${page.totalPages}',
              style: const TextStyle(fontSize: 12, color: AppColors.text2),
            ),
          ),
          OutlinedButton(
            onPressed: page.hasNext ? onNext : null,
            child: const Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('Next'),
                SizedBox(width: 4),
                Icon(Icons.chevron_right, size: 16),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// A table row that shows [AppColors.rowHover] under the mouse, unless it
/// already carries a state colour (selected / ticked), which wins.
///
/// With [proximity] (Live Incidents) the row is also coloured by how many
/// other live reports are within 100 m:
///  * low      - default styling;
///  * moderate - amber gradient and left accent;
///  * high     - red gradient and accent that pulse, to catch the eye.
/// The pulse stops on its own when the cluster shrinks, and is replaced by a
/// static highlight when the system asks for reduced motion.
class _HoverRow extends StatefulWidget {
  final Color? color;
  final ProximityInfo? proximity;
  final EdgeInsetsGeometry padding;
  final Widget child;

  const _HoverRow({
    required this.color,
    required this.padding,
    required this.child,
    this.proximity,
  });

  @override
  State<_HoverRow> createState() => _HoverRowState();
}

class _HoverRowState extends State<_HoverRow>
    with SingleTickerProviderStateMixin {
  bool _hovered = false;

  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  );

  ProximityLevel get _level => widget.proximity?.level ?? ProximityLevel.low;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncPulse();
  }

  @override
  void didUpdateWidget(covariant _HoverRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncPulse();
  }

  /// Runs the controller only while the row is in a high-density cluster.
  void _syncPulse() {
    final shouldPulse =
        _level == ProximityLevel.high && !MediaQuery.disableAnimationsOf(context);

    if (shouldPulse && !_pulse.isAnimating) {
      _pulse.repeat(reverse: true);
    } else if (!shouldPulse && _pulse.isAnimating) {
      _pulse.stop();
      _pulse.value = 0;
    }
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  /// Background of the row. [t] runs 0 -> 1 -> 0 while the pulse plays.
  BoxDecoration _decoration(double t) {
    final base = widget.color ?? (_hovered ? AppColors.rowHover : null);

    switch (_level) {
      case ProximityLevel.low:
        return BoxDecoration(color: base);

      case ProximityLevel.moderate:
        return BoxDecoration(
          color: base,
          gradient: LinearGradient(
            colors: [
              AppColors.warning.withValues(alpha: 0.20),
              AppColors.warning.withValues(alpha: 0.04),
            ],
          ),
        );

      case ProximityLevel.high:
        return BoxDecoration(
          color: base,
          gradient: LinearGradient(
            colors: [
              AppColors.urgent.withValues(alpha: 0.16 + 0.24 * t),
              AppColors.urgent.withValues(alpha: 0.03 + 0.09 * t),
            ],
          ),
        );
    }
  }

  /// The coloured stripe on the row's left edge. Drawn on top of the row
  /// rather than as a border, so it never shifts the cells.
  Color? _accent(double t) {
    switch (_level) {
      case ProximityLevel.low:
        return null;
      case ProximityLevel.moderate:
        return AppColors.warning;
      case ProximityLevel.high:
        return Color.lerp(
          AppColors.urgent.withValues(alpha: 0.6),
          AppColors.urgent,
          t,
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final info = widget.proximity;

    Widget row = MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: AnimatedBuilder(
        animation: _pulse,
        child: widget.child,
        builder: (context, child) {
          final accent = _accent(_pulse.value);

          return Stack(
            children: [
              Container(
                decoration: _decoration(_pulse.value),
                padding: widget.padding,
                child: child,
              ),
              if (accent != null)
                Positioned(
                  left: 0,
                  top: 0,
                  bottom: 0,
                  width: 4,
                  child: ColoredBox(color: accent),
                ),
            ],
          );
        },
      ),
    );

    if (info != null && _level != ProximityLevel.low) {
      row = Tooltip(
        message: '${info.nearby} other '
            '${info.nearby == 1 ? 'person' : 'people'} reported this within '
            '${kClusterRadiusMeters.round()} m in the last hour',
        waitDuration: const Duration(milliseconds: 400),
        child: row,
      );
    }

    return row;
  }
}

// ─── Corroboration ─────────────────────────────────────────────────────────

/// Small pills under the reference number: how many different people reported
/// this incident, and how many repeats from the same reporter were added to it.
class _CorroborationPills extends StatelessWidget {
  final ReportModel report;

  const _CorroborationPills({required this.report});

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 4,
      runSpacing: 3,
      children: [
        if (report.isCorroborated)
          _Pill(
            icon: Icons.groups_outlined,
            label: '${report.peopleReporting} reporters',
            tooltip: '${report.nearbyReportCount} other '
                '${report.nearbyReportCount == 1 ? 'person' : 'people'} '
                'reported this kind of incident within '
                '${kClusterRadiusMeters.round()} m in the last hour.',
          ),
        if (report.hasFollowUps)
          _Pill(
            icon: Icons.add_comment_outlined,
            label: '+${report.followUps.length} follow-up'
                '${report.followUps.length == 1 ? '' : 's'}',
            tooltip: 'The same reporter sent more details. Open the report '
                'to read them.',
          ),
      ],
    );
  }
}

class _Pill extends StatelessWidget {
  final IconData icon;
  final String label;
  final String tooltip;

  const _Pill({required this.icon, required this.label, required this.tooltip});

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      waitDuration: const Duration(milliseconds: 400),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        decoration: BoxDecoration(
          color: AppColors.infoBg,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 11, color: AppColors.info),
            const SizedBox(width: 3),
            Text(
              label,
              style: const TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w600,
                color: AppColors.info,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ─── Priority badge (read-only — editing happens in the detail dialog) ─────

class _PriorityBadge extends StatelessWidget {
  final ReportPriorityEnum priority;

  const _PriorityBadge({required this.priority});

  @override
  Widget build(BuildContext context) {
    final color = priorityColor(priority);
    final backgroundColor = priorityBackgroundColor(priority);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Text(
        priorityLabel(priority),
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w600,
          color: color,
        ),
      ),
    );
  }
}

// ─── Row ───────────────────────────────────────────────────────────────────

class _ReportRow extends ConsumerWidget {
  final ReportModel report;
  final bool showConcernType;
  final bool showDepartment;
  final Map<String, String>? reporterNames;
  final bool showCheckbox;
  final bool selectable;
  final bool checked;
  final ValueChanged<bool>? onCheckChanged;
  final double actionWidth;
  final bool isSelected;
  final bool showProximity;
  final VoidCallback onView;
  final VoidCallback? onFocusOnMap;
  final VoidCallback? onTrack;

  const _ReportRow({
    required this.report,
    required this.showConcernType,
    required this.showDepartment,
    required this.reporterNames,
    required this.showCheckbox,
    required this.selectable,
    required this.checked,
    required this.onCheckChanged,
    required this.actionWidth,
    required this.isSelected,
    required this.showProximity,
    required this.onView,
    required this.onFocusOnMap,
    required this.onTrack,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Only rebuilds this row when *this* reporter's entry changes.
    final names = reporterNames;
    final storedName = names != null
        ? names[report.userID]
        : ref
            .watch(reportProvider.select((s) => s.reporters[report.userID]))
            ?.fullName;

    // A verified reporter's name is locked in the report's snapshot; the live
    // account name is only the fallback for reports without one.
    final fullName = report.lockedReporterName ?? storedName?.trim() ?? '';
    final reporterName = fullName.isNotEmpty
        ? fullName
        : report.reporterName.trim().isNotEmpty
            ? report.reporterName
            : report.contactNumber.isNotEmpty
                ? 'Guest ${report.contactNumber}'
                : 'Unknown reporter';

    // Watched only on Live Incidents; select() so a row rebuilds only when
    // ITS own density changes.
    final proximity = showProximity
        ? ref.watch(
            reportProximityProvider.select((m) => m[report.reportID]),
          )
        : null;

    return _HoverRow(
      proximity: proximity,
      // Subtle tint on the incident currently highlighted on the map.
      color: isSelected
          ? AppColors.active.withAlpha(22)
          : (checked ? AppColors.active.withAlpha(12) : null),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 7),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          if (showCheckbox)
            SizedBox(
              width: _selectColumnWidth,
              child: selectable
                  ? Align(
                      alignment: Alignment.centerLeft,
                      child: Tooltip(
                        message: 'Select for bulk PDF export',
                        child: Checkbox(
                          visualDensity: VisualDensity.compact,
                          value: checked,
                          onChanged: (v) => onCheckChanged?.call(v ?? false),
                        ),
                      ),
                    )
                  : null,
            ),
          Expanded(
            flex: 2,
            child: Padding(
              padding: const EdgeInsets.only(right: _cellGap),
              child: Text(
                reporterName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: AppColors.text1,
                ),
              ),
            ),
          ),
          SizedBox(
            width: _referenceWidth,
            child: Padding(
              padding: const EdgeInsets.only(right: _cellGap),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    report.referenceNumber,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style:
                        const TextStyle(fontSize: 13, color: AppColors.text1),
                  ),
                  if (report.isCorroborated || report.hasFollowUps)
                    Padding(
                      padding: const EdgeInsets.only(top: 3),
                      child: _CorroborationPills(report: report),
                    ),
                ],
              ),
            ),
          ),
          SizedBox(
            width: _createdWidth,
            child: Padding(
              padding: const EdgeInsets.only(right: _cellGap),
              child: _CreatedCell(createdAt: report.createdAt),
            ),
          ),
          Expanded(
            flex: 3,
            child: Padding(
              padding: const EdgeInsets.only(right: _cellGap),
              child: Text(
                report.description.isEmpty ? '—' : report.description,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 13, color: AppColors.text2),
              ),
            ),
          ),
          SizedBox(
            width: _reportTypeWidth,
            child: Padding(
              padding: const EdgeInsets.only(right: _cellGap),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    reportTypeLabel(report.reportType),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style:
                        const TextStyle(fontSize: 13, color: AppColors.text1),
                  ),
                  // Police concern, folded in from its old column.
                  if (showConcernType && report.policeConcernType != null)
                    Text(
                      policeConcernTypeLabel(report.policeConcernType!),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 11.5,
                        color: AppColors.text2,
                      ),
                    ),
                  // Fire type, same slot. Only fire reports carry one, so no
                  // flag is needed: other departments simply never show it.
                  if (report.emergencyType == EmergencyType.fire &&
                      report.fireType != null)
                    Text(
                      report.fireType!.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 11.5,
                        color: AppColors.text2,
                      ),
                    ),
                ],
              ),
            ),
          ),
          if (showDepartment) ...[
            SizedBox(
              width: _departmentWidth,
              child: Padding(
                padding: const EdgeInsets.only(right: _cellGap),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: DepartmentChip(type: report.emergencyType),
                ),
              ),
            ),
            SizedBox(
              width: _agencyWidth,
              child: Padding(
                padding: const EdgeInsets.only(right: _cellGap),
                child: Text(
                  report.assignedAgencyLabel.isEmpty
                      ? '—'
                      : report.assignedAgencyLabel,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 13, color: AppColors.text1),
                ),
              ),
            ),
          ],
          SizedBox(
            width: _unitWidth,
            child: Padding(
              padding: const EdgeInsets.only(right: _cellGap),
              child: _AssignedUnitCell(report: report),
            ),
          ),
          SizedBox(
            width: _priorityWidth,
            child: _PriorityBadge(priority: report.priority),
          ),
          SizedBox(
            width: actionWidth,
            child: Row(
              // Icon slots on the left, View in its own slot on the right:
              // the ACTION header is centred over that View slot.
              children: [
                if (onFocusOnMap != null)
                  SizedBox(
                    width: _pinSlotWidth,
                    child: IconButton(
                      tooltip: 'Go to pin on map',
                      visualDensity: VisualDensity.compact,
                      iconSize: 18,
                      icon: Icon(
                        Icons.my_location,
                        color: isSelected ? AppColors.brand : AppColors.text2,
                      ),
                      onPressed: onFocusOnMap,
                    ),
                  ),
                if (onTrack != null)
                  SizedBox(
                    width: _trackSlotWidth,
                    child: report.isResponderTrackable
                        ? IconButton(
                            tooltip: 'Track responder',
                            visualDensity: VisualDensity.compact,
                            iconSize: 18,
                            icon: const Icon(
                              Icons.person_pin_circle_outlined,
                              color: AppColors.info,
                            ),
                            onPressed: onTrack,
                          )
                        : null,
                  ),
                SizedBox(
                  width: _viewSlotWidth,
                  child: Center(
                    child: TextButton(
                      onPressed: onView,
                      child: const Text('View'),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}