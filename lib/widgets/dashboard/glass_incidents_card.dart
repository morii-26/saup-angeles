import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/enum/report_priority.dart';
import '/enum/report_type.dart';
import '/models/report_model.dart';
import '/services/clock/app_clock.dart';
import '/utils/glass_theme.dart';
import '/utils/relative_time.dart';
import '/viewmodels/reports_viewmodel.dart';
import '/widgets/glass/glass_card.dart';
import '/widgets/glass/glass_pieces.dart';

/// The "Active Incidents" glass table of the dashboard home tab: Reporter &
/// Code, Location & Overview, Assigned Unit, Priority and Action.
///
/// Presentational: the caller passes the rows ([reports], in priority order, already
/// limited) and what the buttons do. [onDispatch] is optional; when null the
/// Action column only has View (the home tab is view-only, see
/// DashboardHomeView).
class GlassIncidentsCard extends StatefulWidget {
  const GlassIncidentsCard({
    super.key,
    required this.title,
    required this.reports,
    required this.totalActive,
    required this.isLoading,
    required this.onView,
    this.errorMessage,
    this.onViewAll,
    this.onDispatch,
  });

  final String title;
  final List<ReportModel> reports;

  /// All unresolved reports (the pill); [reports] may be just the top few.
  final int totalActive;
  final bool isLoading;
  final String? errorMessage;
  final ValueChanged<ReportModel> onView;
  final VoidCallback? onViewAll;
  final ValueChanged<ReportModel>? onDispatch;

  @override
  State<GlassIncidentsCard> createState() => _GlassIncidentsCardState();
}

class _GlassIncidentsCardState extends State<GlassIncidentsCard> {
  Timer? _ticker;

  @override
  void initState() {
    super.initState();

    // "Reported 7 min ago" must keep counting while nothing else changes.
    _ticker = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final error = widget.errorMessage;

    final Widget body;

    if (error != null && widget.reports.isEmpty) {
      body = _Message(
        icon: Icons.error_outline_rounded,
        title: 'Could not load incidents',
        subtitle: error,
      );
    } else if (widget.isLoading && widget.reports.isEmpty) {
      body = const Padding(
        padding: EdgeInsets.symmetric(vertical: 32),
        child: Center(
          child: SizedBox(
            width: 22,
            height: 22,
            child: CircularProgressIndicator(
              strokeWidth: 2.5,
              color: GlassColors.themeRed,
            ),
          ),
        ),
      );
    } else if (widget.reports.isEmpty) {
      body = const _Message(
        icon: Icons.inbox_outlined,
        title: 'No active incidents',
        subtitle: 'Incidents will appear here once reported',
      );
    } else {
      body = _IncidentsTable(
        reports: widget.reports,
        now: AppClock.now(),
        onView: widget.onView,
        onDispatch: widget.onDispatch,
      );
    }

    return GlassCard(
      strongFill: true,
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    Text(
                      widget.title,
                      style: GlassText.sans(
                        size: 18,
                        weight: FontWeight.w700,
                        letterSpacing: -0.3,
                      ),
                    ),
                    GlassPill(
                      label: '${widget.totalActive} Active',
                      size: 12,
                      foreground: GlassColors.danger,
                      background: GlassColors.lighterRed,
                      border: GlassColors.redTint,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 2,
                      ),
                    ),
                  ],
                ),
              ),
              if (widget.onViewAll != null) ...[
                const SizedBox(width: 12),
                GlassLink(
                  label: 'View All Incidents',
                  color: GlassColors.themeRed,
                  onPressed: widget.onViewAll,
                  trailing: const Icon(
                    Icons.chevron_right_rounded,
                    size: 16,
                    color: GlassColors.themeRed,
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 16),
          body,
        ],
      ),
    );
  }
}

class _Message extends StatelessWidget {
  const _Message({
    required this.icon,
    required this.title,
    required this.subtitle,
  });

  final IconData icon;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 28),
      child: Column(
        children: [
          Icon(icon, size: 30, color: GlassColors.textMuted),
          const SizedBox(height: 8),
          Text(
            title,
            style: GlassText.sans(size: 14, weight: FontWeight.w700),
          ),
          const SizedBox(height: 2),
          Text(
            subtitle,
            textAlign: TextAlign.center,
            style: GlassText.sans(size: 12, color: GlassColors.textMuted),
          ),
        ],
      ),
    );
  }
}

// ─── Table ─────────────────────────────────────────────────────────────────

/// Below this width the table keeps its proportions and scrolls sideways
/// instead of squeezing its columns until the text wraps letter by letter.
const _minTableWidth = 760.0;

const _priorityColumn = 104.0;

class _IncidentsTable extends StatelessWidget {
  const _IncidentsTable({
    required this.reports,
    required this.now,
    required this.onView,
    required this.onDispatch,
  });

  final List<ReportModel> reports;
  final DateTime now;
  final ValueChanged<ReportModel> onView;
  final ValueChanged<ReportModel>? onDispatch;

  @override
  Widget build(BuildContext context) {
    final actionColumn = onDispatch == null ? 72.0 : 172.0;

    return LayoutBuilder(
      builder: (context, constraints) {
        final width = math.max(constraints.maxWidth, _minTableWidth);

        final table = SizedBox(
          width: width,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _HeaderRow(actionColumn: actionColumn),
              for (var i = 0; i < reports.length; i++)
                _ReportRow(
                  report: reports[i],
                  now: now,
                  isLast: i == reports.length - 1,
                  actionColumn: actionColumn,
                  onView: onView,
                  onDispatch: onDispatch,
                ),
            ],
          ),
        );

        if (constraints.maxWidth >= _minTableWidth) return table;

        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: table,
        );
      },
    );
  }
}

class _HeaderRow extends StatelessWidget {
  const _HeaderRow({required this.actionColumn});

  final double actionColumn;

  @override
  Widget build(BuildContext context) {
    TextStyle style() => GlassText.mono(
          size: 11,
          weight: FontWeight.w700,
          color: GlassColors.textMuted,
          letterSpacing: 0.6,
        );

    Widget cell(String text, {TextAlign align = TextAlign.left}) => Text(
          text.toUpperCase(),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textAlign: align,
          style: style(),
        );

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: GlassColors.pageDark,
        borderRadius: BorderRadius.circular(8),
        border: const Border(
          bottom: BorderSide(color: GlassColors.cardBorder),
        ),
      ),
      child: Row(
        children: [
          Expanded(flex: 26, child: cell('Reporter & Code')),
          Expanded(flex: 28, child: cell('Location & Overview')),
          Expanded(flex: 18, child: cell('Assigned Unit')),
          SizedBox(width: _priorityColumn, child: cell('Priority')),
          SizedBox(
            width: actionColumn,
            child: cell('Action', align: TextAlign.right),
          ),
        ],
      ),
    );
  }
}

class _ReportRow extends ConsumerStatefulWidget {
  const _ReportRow({
    required this.report,
    required this.now,
    required this.isLast,
    required this.actionColumn,
    required this.onView,
    required this.onDispatch,
  });

  final ReportModel report;
  final DateTime now;
  final bool isLast;
  final double actionColumn;
  final ValueChanged<ReportModel> onView;
  final ValueChanged<ReportModel>? onDispatch;

  @override
  ConsumerState<_ReportRow> createState() => _ReportRowState();
}

class _ReportRowState extends ConsumerState<_ReportRow> {
  bool _hovered = false;

  /// Same fallback chain as the Reports table: the reporter's account name,
  /// then the name typed on an SMS report, then the contact number.
  String _reporterName(String? accountName) {
    final report = widget.report;
    // The locked verified-profile snapshot wins over the live account name.
    final fromAccount = report.lockedReporterName ?? accountName?.trim() ?? '';

    if (fromAccount.isNotEmpty) return fromAccount;
    if (report.reporterName.trim().isNotEmpty) return report.reporterName;
    if (report.contactNumber.isNotEmpty) return 'Guest ${report.contactNumber}';

    final id = report.userID;

    return 'Reporter ${id.substring(0, math.min(6, id.length))}';
  }

  @override
  Widget build(BuildContext context) {
    final report = widget.report;

    final accountName = ref
        .watch(reportProvider.select((s) => s.reporters[report.userID]))
        ?.fullName;

    final urgent = report.priority == ReportPriorityEnum.critical ||
        report.priority == ReportPriorityEnum.high;

    final overview = report.description.trim();
    final location = report.locationDescription.trim();
    final unit = report.assignedResponderName.trim();
    final dispatch = widget.onDispatch;

    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
        decoration: BoxDecoration(
          color: !_hovered
              ? Colors.transparent
              : (report.priority == ReportPriorityEnum.critical
                  ? GlassColors.lighterRed.withValues(alpha: 0.2)
                  : GlassColors.pageDark.withValues(alpha: 0.6)),
          border: widget.isLast
              ? null
              : const Border(
                  bottom: BorderSide(color: GlassColors.cardBorder),
                ),
        ),
        child: Row(
          children: [
            // Reporter & Code
            Expanded(
              flex: 26,
              child: Padding(
                padding: const EdgeInsets.only(right: 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      report.referenceNumber,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GlassText.mono(
                        size: 13,
                        weight: FontWeight.w700,
                        letterSpacing: 0.2,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      _reporterName(accountName),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GlassText.sans(
                        size: 12,
                        weight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      overview.isEmpty
                          ? report.reportType.label
                          : '${report.reportType.label} • $overview',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GlassText.mono(
                        size: 11,
                        weight: FontWeight.w500,
                        color: GlassColors.textMuted,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            // Location & Overview
            Expanded(
              flex: 28,
              child: Padding(
                padding: const EdgeInsets.only(right: 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Padding(
                          padding: const EdgeInsets.only(top: 1, right: 4),
                          child: Icon(
                            Icons.location_on_rounded,
                            size: 15,
                            color: urgent
                                ? GlassColors.themeRed
                                : GlassColors.textMuted,
                          ),
                        ),
                        Expanded(
                          child: Text(
                            location.isEmpty ? 'Pinned location' : location,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: GlassText.sans(
                              size: 12,
                              weight: FontWeight.w600,
                              height: 1.3,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Reported ${relativeTimeLabel(report.createdAt, widget.now).toLowerCase()}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GlassText.sans(
                        size: 11,
                        color: GlassColors.textMuted,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            // Assigned Unit
            Expanded(
              flex: 18,
              child: Padding(
                padding: const EdgeInsets.only(right: 12),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: unit.isEmpty
                      ? Text(
                          'Unassigned',
                          style: GlassText.mono(
                            size: 12,
                            weight: FontWeight.w500,
                            color: GlassColors.textMuted,
                          ).copyWith(fontStyle: FontStyle.italic),
                        )
                      : Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: GlassColors.pageDark,
                            borderRadius: BorderRadius.circular(4),
                            border: Border.all(color: GlassColors.cardBorder),
                          ),
                          child: Text(
                            unit,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: GlassText.mono(
                              size: 12,
                              weight: FontWeight.w700,
                            ),
                          ),
                        ),
                ),
              ),
            ),
            // Priority
            SizedBox(
              width: _priorityColumn,
              child: Align(
                alignment: Alignment.centerLeft,
                child: _PriorityChip(priority: report.priority),
              ),
            ),
            // Action
            SizedBox(
              width: widget.actionColumn,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  _TableButton(
                    label: 'View',
                    onPressed: () => widget.onView(report),
                  ),
                  if (dispatch != null) ...[
                    const SizedBox(width: 6),
                    unit.isEmpty
                        ? _TableButton(
                            label: 'Dispatch',
                            primary: true,
                            onPressed: () => dispatch(report),
                          )
                        : const _TableButton(label: 'Assigned'),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PriorityChip extends StatelessWidget {
  const _PriorityChip({required this.priority});

  final ReportPriorityEnum priority;

  @override
  Widget build(BuildContext context) {
    final style = glassPriorityStyle(priority);

    return GlassPill(
      label: style.label.toUpperCase(),
      mono: false,
      size: 10,
      weight: FontWeight.w800,
      letterSpacing: 0.5,
      foreground: style.foreground,
      background: style.background,
      border: style.border,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
    );
  }
}

/// View / Dispatch / Assigned. [onPressed] null draws it disabled (the
/// "Assigned" state).
class _TableButton extends StatelessWidget {
  const _TableButton({
    required this.label,
    this.onPressed,
    this.primary = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool primary;

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null;
    final radius = BorderRadius.circular(8);

    final Color background;
    final Color foreground;
    final Color? border;

    if (primary) {
      background = GlassColors.themeRed;
      foreground = Colors.white;
      border = null;
    } else {
      background = GlassColors.pageDark;
      foreground = enabled ? GlassColors.textFull : GlassColors.textMuted;
      border = GlassColors.cardBorder;
    }

    return Material(
      color: background,
      shape: RoundedRectangleBorder(
        borderRadius: radius,
        side: border == null ? BorderSide.none : BorderSide(color: border),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onPressed,
        hoverColor: primary
            ? GlassColors.danger.withValues(alpha: 0.5)
            : GlassColors.cardBorder.withValues(alpha: 0.6),
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: primary ? 14 : 10,
            vertical: 7,
          ),
          child: Text(
            label,
            style: GlassText.sans(
              size: 12,
              weight: FontWeight.w600,
              color: foreground,
            ),
          ),
        ),
      ),
    );
  }
}
