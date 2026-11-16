import 'dart:math' as math;
import '/services/clock/app_clock.dart';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '/enum/shift_owner_type.dart';
import '/enum/shift_pattern.dart';
import '/models/shift_model.dart';
import '/models/team_model.dart';
import '/providers/schedule_providers.dart';
import '/providers/team_provider.dart';
import '/utils/app_colors.dart';
import '/utils/schedule_labels.dart';
import '/utils/schedule_time.dart';
import '/widgets/common/app_dialog.dart';
import 'shift_dialog.dart';
import '/utils/glass_dashboard_theme.dart';

/// One owner's row of the grid: a team, or a responder with a personal shift.
class _OwnerRow {
  final ShiftOwnerType type;
  final String id;
  final String label;
  final String caption;
  final List<ShiftModel> shifts;

  const _OwnerRow({
    required this.type,
    required this.id,
    required this.label,
    required this.caption,
    required this.shifts,
  });
}

/// One week of the schedule: owners down the side, Monday to Sunday across,
/// with arrows to move between weeks. A shift sits in the column of the date
/// it STARTS; "(+1)" marks one that ends the next day. Weekly shifts repeat
/// in every week; a rotating cycle lands on different weekdays as the weeks
/// go by, which is why the grid is date-based. Tap a shift to edit or delete
/// it.
class WeeklyScheduleCard extends ConsumerStatefulWidget {
  const WeeklyScheduleCard({super.key});

  static const double _labelWidth = 220;
  static const double _dayMinWidth = 112;

  @override
  ConsumerState<WeeklyScheduleCard> createState() =>
      _WeeklyScheduleCardState();
}

class _WeeklyScheduleCardState extends ConsumerState<WeeklyScheduleCard> {
  /// 0 = this week, -1 = last week, 1 = next week...
  int _weekOffset = 0;

  @override
  Widget build(BuildContext context) {
    final shiftsAsync = ref.watch(shiftsProvider);
    final teamState = ref.watch(teamProvider);
    final owners = ref.watch(scheduleOwnersProvider);
    final now = ref.watch(scheduleClockProvider).value ?? AppClock.now();

    final local = now.toUtc().add(phUtcOffset);
    final today = DateTime.utc(local.year, local.month, local.day);
    final monday = today
        .subtract(Duration(days: today.weekday - 1))
        .add(Duration(days: 7 * _weekOffset));
    final dates = [
      for (var i = 0; i < 7; i++) monday.add(Duration(days: i)),
    ];

    final rangeLabel =
        '${DateFormat('MMM d').format(dates.first)} – '
        '${DateFormat('MMM d').format(dates.last)}';

    return Container(
      decoration: panelDecoration(context, radius: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.all(18),
            child: Wrap(
              spacing: 10,
              runSpacing: 10,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                const Text(
                  'Schedule',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                ),
                IconButton(
                  tooltip: 'Previous week',
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.chevron_left),
                  onPressed: () => setState(() => _weekOffset--),
                ),
                Text(
                  rangeLabel,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: AppColors.text1,
                  ),
                ),
                IconButton(
                  tooltip: 'Next week',
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.chevron_right),
                  onPressed: () => setState(() => _weekOffset++),
                ),
                if (_weekOffset != 0)
                  TextButton(
                    onPressed: () => setState(() => _weekOffset = 0),
                    child: const Text('This week'),
                  ),
                ElevatedButton.icon(
                  onPressed: () => showAppDialog(
                    context: context,
                    barrierDismissible: false,
                    builder: (_) => const ShiftDialog(),
                  ),
                  icon: const Icon(Icons.add),
                  label: const Text('Add Shift'),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          shiftsAsync.when(
            loading: () => const Padding(
              padding: EdgeInsets.symmetric(vertical: 40),
              child: Center(child: CircularProgressIndicator()),
            ),
            error: (_, _) => const Padding(
              padding: EdgeInsets.all(18),
              child: Text(
                'Could not load the schedule.',
                style: TextStyle(color: AppColors.error),
              ),
            ),
            data: (shifts) {
              final rows = _rows(shifts, teamState.teams, owners);

              if (rows.isEmpty) return const _EmptyGrid();

              return LayoutBuilder(
                builder: (context, constraints) {
                  final width = math.max(
                    constraints.maxWidth,
                    WeeklyScheduleCard._labelWidth +
                        WeeklyScheduleCard._dayMinWidth * 7,
                  );

                  return SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: SizedBox(
                      width: width,
                      child: Column(
                        children: [
                          _HeaderRow(dates: dates, today: today),
                          for (final row in rows) ...[
                            const Divider(height: 1),
                            _GridRow(row: row, dates: dates, today: today),
                          ],
                        ],
                      ),
                    ),
                  );
                },
              );
            },
          ),
        ],
      ),
    );
  }

  List<_OwnerRow> _rows(
    List<ShiftModel> shifts,
    List<TeamModel> teams,
    ScheduleOwners owners,
  ) {
    final rows = <_OwnerRow>[];

    for (final team in teams) {
      rows.add(
        _OwnerRow(
          type: ShiftOwnerType.team,
          id: team.id,
          label: team.teamName,
          caption:
              '${team.memberCount} ${team.memberCount == 1 ? 'member' : 'members'}',
          shifts: [
            for (final s in shifts)
              if (s.ownerType == ShiftOwnerType.team && s.ownerID == team.id) s,
          ],
        ),
      );
    }

    final personal = <String, List<ShiftModel>>{};

    for (final s in shifts) {
      if (s.ownerType != ShiftOwnerType.responder) continue;
      if (!owners.responders.containsKey(s.ownerID)) continue;

      personal.putIfAbsent(s.ownerID, () => []).add(s);
    }

    final personalRows = [
      for (final entry in personal.entries)
        _OwnerRow(
          type: ShiftOwnerType.responder,
          id: entry.key,
          label: owners.responders[entry.key]!,
          caption: owners.partnerIds.contains(entry.key)
              ? 'Partner officer'
              : 'Individual schedule',
          shifts: entry.value,
        ),
    ]..sort((a, b) => a.label.toLowerCase().compareTo(b.label.toLowerCase()));

    return [...rows, ...personalRows];
  }
}

class _EmptyGrid extends StatelessWidget {
  const _EmptyGrid();

  @override
  Widget build(BuildContext context) {
    return const Padding(
      padding: EdgeInsets.symmetric(vertical: 40, horizontal: 18),
      child: Center(
        child: Column(
          children: [
            Icon(Icons.calendar_month_outlined, size: 44, color: AppColors.text3),
            SizedBox(height: 10),
            Text(
              'No shifts yet',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                color: AppColors.text2,
              ),
            ),
            SizedBox(height: 4),
            Text(
              'Create a team on the Responders tab, then add its shift here. '
              'You can also add a shift for one responder.',
              textAlign: TextAlign.center,
              style: TextStyle(color: AppColors.text3),
            ),
          ],
        ),
      ),
    );
  }
}

class _HeaderRow extends StatelessWidget {
  final List<DateTime> dates;
  final DateTime today;

  const _HeaderRow({required this.dates, required this.today});

  @override
  Widget build(BuildContext context) {
    return Container(
      color: tableHeaderFill(context),
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        children: [
          const SizedBox(
            width: WeeklyScheduleCard._labelWidth,
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: 18),
              child: Text(
                'Team / Responder',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: AppColors.text2,
                ),
              ),
            ),
          ),
          for (final date in dates)
            Expanded(
              child: Center(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: date == today ? AppColors.activeBg : null,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    '${kWeekdayShort[date.weekday - 1]} ${date.day}',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: date == today ? AppColors.active : AppColors.text2,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _GridRow extends StatelessWidget {
  final _OwnerRow row;
  final List<DateTime> dates;
  final DateTime today;

  const _GridRow({required this.row, required this.dates, required this.today});

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: WeeklyScheduleCard._labelWidth,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 12, 6, 12),
            child: Row(
              children: [
                Icon(
                  row.type == ShiftOwnerType.team
                      ? Icons.groups_outlined
                      : Icons.person_outline,
                  color: AppColors.slateLight,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        row.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: AppColors.text1,
                        ),
                      ),
                      Text(
                        row.caption,
                        style: const TextStyle(
                          fontSize: 12,
                          color: AppColors.text2,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Add a shift for ${row.label}',
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.add_circle_outline, size: 20),
                  onPressed: () => showAppDialog(
                    context: context,
                    barrierDismissible: false,
                    builder: (_) => ShiftDialog(
                      initialOwnerType: row.type,
                      initialOwnerId: row.id,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        for (final date in dates)
          Expanded(
            child: Container(
              constraints: const BoxConstraints(minHeight: 64),
              color: date == today ? const Color(0xFFF5F9FF) : null,
              padding: const EdgeInsets.fromLTRB(6, 10, 6, 6),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final s in _shiftsOn(date)) _ShiftChip(shift: s, date: date),
                ],
              ),
            ),
          ),
      ],
    );
  }

  /// The shifts that START on [date], earliest first.
  List<ShiftModel> _shiftsOn(DateTime date) {
    final list = [
      for (final s in row.shifts)
        if (s.runsOn(date)) s,
    ]..sort((a, b) => a.startMinutes.compareTo(b.startMinutes));

    return list;
  }
}

class _ShiftChip extends StatelessWidget {
  final ShiftModel shift;
  final DateTime date;

  const _ShiftChip({required this.shift, required this.date});

  String get _tooltip {
    final range = [
      if (shift.effectiveFrom.isNotEmpty) 'from ${shift.effectiveFrom}',
      if (shift.effectiveUntil.isNotEmpty) 'until ${shift.effectiveUntil}',
    ].join(' ');

    final String pattern;

    if (shift.pattern == ShiftPattern.cycle) {
      pattern =
          'Rotating: ${cycleSummary(shift.cycleLengthDays, shift.cycleWorkDays)}'
          ' · day ${shift.cyclePosition(date)} of ${shift.cycleLengthDays}'
          ' · cycle started ${shift.cycleStartDate}';
    } else {
      pattern = daysSummary(shift.daysOfWeek);
    }

    return '$pattern · ${durationLabel(shift.durationMinutes)}'
        '${range.isEmpty ? '' : ' · $range'}\nTap to edit';
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Tooltip(
        message: _tooltip,
        child: InkWell(
          borderRadius: BorderRadius.circular(6),
          onTap: () => showAppDialog(
            context: context,
            barrierDismissible: false,
            builder: (_) => ShiftDialog(shift: shift),
          ),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            decoration: BoxDecoration(
              color: AppColors.activeBg,
              borderRadius: BorderRadius.circular(6),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (shift.pattern == ShiftPattern.cycle) ...[
                  const Icon(Icons.autorenew, size: 12, color: AppColors.active),
                  const SizedBox(width: 4),
                ],
                if (shift.crossesMidnight) ...[
                  const Icon(
                    Icons.nightlight_round,
                    size: 12,
                    color: AppColors.active,
                  ),
                  const SizedBox(width: 4),
                ],
                Flexible(
                  child: Text(
                    timesLabel(shift.startTime, shift.endTime),
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: AppColors.active,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
