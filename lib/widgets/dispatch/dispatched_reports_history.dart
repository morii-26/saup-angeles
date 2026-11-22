import 'package:flutter/material.dart';
import '/services/clock/app_clock.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '/enum/emergency_type.dart';
import '/enum/report_status.dart';
import '/models/dispatched_report_entry.dart';
import '/models/responder_model.dart';
import '/providers/responder_history_provider.dart';
import '/utils/app_colors.dart';
import '/utils/responder_history_filter.dart';
import '/widgets/common/dialog_kit.dart';
import '/utils/glass_dashboard_theme.dart';

/// The "Dispatched Reports" log for one responder, with a date-range filter.
///
/// The list is read once (see [dispatchedReportsProvider]); the range only
/// filters what is already loaded, so picking dates is instant.
class DispatchedReportsHistory extends ConsumerStatefulWidget {
  final ResponderModel responder;

  const DispatchedReportsHistory({super.key, required this.responder});

  @override
  ConsumerState<DispatchedReportsHistory> createState() =>
      _DispatchedReportsHistoryState();
}

class _DispatchedReportsHistoryState
    extends ConsumerState<DispatchedReportsHistory> {
  /// A view preference of this open dialog, not data other screens care
  /// about, so it stays local (same approach as the summary card toggle).
  DateTimeRange? _range;

  static final _dateFormat = DateFormat('MMM d, y');
  static final _dateTimeFormat = DateFormat('MMM d, y · h:mm a');

  ResponderHistoryKey get _key => (
        responderId: widget.responder.id,
        isPartner: widget.responder.isPartner,
      );

  DateTime get _today {
    final now = AppClock.now();
    return DateTime(now.year, now.month, now.day);
  }

  Future<void> _pickRange() async {
    final now = AppClock.now();

    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(now.year - 5),
      lastDate: DateTime(now.year + 1),
      initialDateRange: _range,
      helpText: 'Filter by dispatch date',
    );

    if (picked == null || !mounted) return;

    setState(() => _range = picked);
  }

  void _preset(int days) {
    // "Last 7 days" = today and the 6 days before it.
    setState(() {
      _range = DateTimeRange(
        start: _today.subtract(Duration(days: days - 1)),
        end: _today,
      );
    });
  }

  String get _rangeLabel {
    final range = _range;
    if (range == null) return 'Any date';

    final start = _dateFormat.format(range.start);
    final end = _dateFormat.format(range.end);

    return start == end ? start : '$start – $end';
  }

  @override
  Widget build(BuildContext context) {
    final history = ref.watch(dispatchedReportsProvider(_key));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildFilterBar(history),
        const SizedBox(height: 14),
        history.when(
          loading: () => const Padding(
            padding: EdgeInsets.symmetric(vertical: 36),
            child: Center(child: CircularProgressIndicator()),
          ),
          error: (error, _) => DialogCallout(
            tone: DialogTone.danger,
            icon: Icons.error_outline,
            title: 'Could not load the history',
            message: 'Check your connection and try again.',
          ),
          data: (entries) {
            final visible = filterDispatchedByDateRange(entries, _range);

            if (entries.isEmpty) {
              return const _EmptyHistory(
                message: 'This responder has not been dispatched to any '
                    'report yet.',
              );
            }

            if (visible.isEmpty) {
              return const _EmptyHistory(
                message: 'No dispatched reports in this date range.',
              );
            }

            return Column(
              children: [
                for (final entry in visible) ...[
                  _HistoryRow(
                    entry: entry,
                    dateTimeFormat: _dateTimeFormat,
                  ),
                  const SizedBox(height: 10),
                ],
              ],
            );
          },
        ),
      ],
    );
  }

  Widget _buildFilterBar(AsyncValue<List<DispatchedReportEntry>> history) {
    final total = history.value?.length;
    final shown = history.hasValue
        ? filterDispatchedByDateRange(history.requireValue, _range).length
        : null;

    return Wrap(
      spacing: 8,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        OutlinedButton.icon(
          onPressed: _pickRange,
          icon: const Icon(Icons.date_range_outlined, size: 18),
          label: Text(_rangeLabel),
          style: OutlinedButton.styleFrom(
            foregroundColor: AppColors.text1,
            side: const BorderSide(color: AppColors.border),
            minimumSize: const Size(0, 40),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(8),
            ),
          ),
        ),
        ActionChip(
          label: const Text('Today'),
          onPressed: () => _preset(1),
        ),
        ActionChip(
          label: const Text('Last 7 days'),
          onPressed: () => _preset(7),
        ),
        ActionChip(
          label: const Text('Last 30 days'),
          onPressed: () => _preset(30),
        ),
        if (_range != null)
          TextButton.icon(
            onPressed: () => setState(() => _range = null),
            icon: const Icon(Icons.close, size: 16),
            label: const Text('Clear'),
          ),
        IconButton(
          tooltip: 'Reload',
          onPressed: () => ref.invalidate(dispatchedReportsProvider(_key)),
          icon: const Icon(Icons.refresh, size: 20),
        ),
        if (total != null && shown != null)
          Text(
            _range == null
                ? '$total ${total == 1 ? 'report' : 'reports'}'
                : '$shown of $total',
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: AppColors.text2,
            ),
          ),
      ],
    );
  }
}

class _EmptyHistory extends StatelessWidget {
  final String message;

  const _EmptyHistory({required this.message});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 32, horizontal: 16),
      decoration: BoxDecoration(
        color: AppColors.dashBg,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        children: [
          const Icon(Icons.history, size: 32, color: AppColors.text3),
          const SizedBox(height: 8),
          Text(
            message,
            textAlign: TextAlign.center,
            style: const TextStyle(color: AppColors.text2),
          ),
        ],
      ),
    );
  }
}

class _HistoryRow extends StatelessWidget {
  final DispatchedReportEntry entry;
  final DateFormat dateTimeFormat;

  const _HistoryRow({required this.entry, required this.dateTimeFormat});

  String _when(DateTime? date) =>
      date == null ? '—' : dateTimeFormat.format(date.toLocal());

  @override
  Widget build(BuildContext context) {
    final detail = entry.description.isNotEmpty
        ? entry.description
        : entry.locationDescription;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: panelDecoration(context, radius: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              SelectableText(
                entry.referenceNumber.isEmpty
                    ? 'Report ${entry.reportID}'
                    : entry.referenceNumber,
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: AppColors.text1,
                ),
              ),
              DialogStatusBadge(
                label: _statusLabel(entry.status),
                tone: _statusTone(entry.status),
              ),
              DialogStatusBadge(label: _typeLabel(entry.serviceType)),
              if (entry.wasPartner)
                const DialogStatusBadge(
                  label: 'As partner',
                  tone: DialogTone.info,
                ),
            ],
          ),
          if (detail.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              detail,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 13,
                height: 1.4,
                color: AppColors.text2,
              ),
            ),
          ],
          const SizedBox(height: 10),
          DialogFieldGrid(
            minColumnWidth: 150,
            spacing: 16,
            runSpacing: 10,
            children: [
              DialogField(label: 'Dispatched', value: _when(entry.assignedAt)),
              DialogField(label: 'Arrived', value: _when(entry.arrivedAt)),
              DialogField(label: 'Resolved', value: _when(entry.resolvedAt)),
            ],
          ),
        ],
      ),
    );
  }

  static String _statusLabel(ReportStatus status) => switch (status) {
        ReportStatus.pending => 'Pending',
        ReportStatus.accepted => 'Accepted',
        ReportStatus.dispatched => 'Dispatched',
        ReportStatus.onScene => 'On Scene',
        ReportStatus.held => 'On Hold',
        ReportStatus.resolved => 'Resolved',
        ReportStatus.cancelled => 'Cancelled',
      };

  static DialogTone _statusTone(ReportStatus status) => switch (status) {
        ReportStatus.resolved => DialogTone.success,
        ReportStatus.onScene => DialogTone.warning,
        ReportStatus.cancelled => DialogTone.neutral,
        ReportStatus.pending || ReportStatus.held => DialogTone.neutral,
        ReportStatus.accepted || ReportStatus.dispatched => DialogTone.info,
      };

  static String _typeLabel(EmergencyType type) =>
      type.name[0].toUpperCase() + type.name.substring(1);
}
