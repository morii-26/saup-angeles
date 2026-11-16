import 'package:flutter/material.dart';
import '/services/clock/app_clock.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/enum/shift_owner_type.dart';
import '/enum/shift_pattern.dart';
import '/models/shift_model.dart';
import '/providers/schedule_providers.dart';
import '/providers/team_provider.dart';
import '/utils/app_colors.dart';
import '/utils/schedule_labels.dart';
import '/utils/schedule_time.dart';
import '/utils/shift_validation.dart';
import '/utils/snackbar_helper.dart';
import '/viewmodels/schedule_actions.dart';
import '/widgets/common/dialog_kit.dart';
import 'schedule_fields.dart';

/// Create a weekly shift ([shift] null) or edit one. Who the shift belongs to
/// is chosen when it is created and cannot change afterwards: to move a shift
/// to someone else, delete it and create a new one.
class ShiftDialog extends ConsumerStatefulWidget {
  final ShiftModel? shift;

  /// Pre-selects the owner when the dialog is opened from a row of the grid.
  final ShiftOwnerType? initialOwnerType;
  final String? initialOwnerId;

  const ShiftDialog({
    super.key,
    this.shift,
    this.initialOwnerType,
    this.initialOwnerId,
  });

  @override
  ConsumerState<ShiftDialog> createState() => _ShiftDialogState();
}

class _ShiftDialogState extends ConsumerState<ShiftDialog> {
  late ShiftOwnerType _ownerType;
  String? _ownerId;
  late Set<int> _days;
  late ShiftPattern _pattern;
  int _cycleLength = 4;
  Set<int> _cycleWork = {1};
  String _cycleStart = '';
  String _start = '';
  String _end = '';
  String _from = '';
  String _until = '';

  bool _isBusy = false;
  String? _error;

  bool get _isCreate => widget.shift == null;

  @override
  void initState() {
    super.initState();

    final shift = widget.shift;

    _ownerType =
        shift?.ownerType ?? widget.initialOwnerType ?? ShiftOwnerType.team;
    _ownerId = shift?.ownerID ?? widget.initialOwnerId;
    _days = {...?shift?.daysOfWeek};
    _pattern = shift?.pattern ?? ShiftPattern.weekly;

    if (shift != null && shift.pattern == ShiftPattern.cycle) {
      _cycleLength = shift.cycleLengthDays;
      _cycleWork = {...shift.cycleWorkDays};
      _cycleStart = shift.cycleStartDate;
    }

    _start = shift?.startTime ?? '';
    _end = shift?.endTime ?? '';
    _from = shift?.effectiveFrom ?? '';
    _until = shift?.effectiveUntil ?? '';
  }

  Future<void> _save() async {
    if (_isBusy) return;

    if (_isCreate && (_ownerId == null || _ownerId!.isEmpty)) {
      setState(() => _error = 'Pick a team or a responder.');
      return;
    }

    final days = _days.toList()..sort();
    final cycleWork = _cycleWork.toList()..sort();

    final problem = validateShiftInput(
      daysOfWeek: days,
      startTime: _start,
      endTime: _end,
      effectiveFrom: _from,
      effectiveUntil: _until,
      pattern: _pattern,
      cycleLengthDays: _cycleLength,
      cycleWorkDays: cycleWork,
      cycleStartDate: _cycleStart,
    );

    if (problem != null) {
      setState(() => _error = problem);
      return;
    }

    final actions = ref.read(scheduleActionsProvider);

    if (actions == null) {
      setState(() => _error = 'You are not signed in as a dispatcher.');
      return;
    }

    setState(() {
      _isBusy = true;
      _error = null;
    });

    final error = _isCreate
        ? await actions.createShift(
            ownerType: _ownerType,
            ownerId: _ownerId!,
            daysOfWeek: days,
            startTime: _start,
            endTime: _end,
            effectiveFrom: _from,
            effectiveUntil: _until,
            pattern: _pattern,
            cycleLengthDays: _cycleLength,
            cycleWorkDays: cycleWork,
            cycleStartDate: _cycleStart,
          )
        : await actions.updateShift(
            widget.shift!.id,
            daysOfWeek: days,
            startTime: _start,
            endTime: _end,
            effectiveFrom: _from,
            effectiveUntil: _until,
            pattern: _pattern,
            cycleLengthDays: _cycleLength,
            cycleWorkDays: cycleWork,
            cycleStartDate: _cycleStart,
          );

    if (!mounted) return;

    if (error != null) {
      setState(() {
        _isBusy = false;
        _error = error;
      });
      return;
    }

    Navigator.of(context).pop();

    SnackbarHelper.showSuccess(
      context,
      _isCreate ? 'Shift added.' : 'Shift updated.',
    );
  }

  Future<void> _delete() async {
    if (_isBusy) return;

    final confirmed = await confirmScheduleDelete(
      context,
      title: 'Delete Shift',
      message:
          'This removes the weekly shift. Leave, swaps and extra shifts that '
          'were added for specific dates are kept.',
      confirmLabel: 'Delete Shift',
    );

    if (!confirmed || !mounted) return;

    final actions = ref.read(scheduleActionsProvider);

    if (actions == null) return;

    setState(() {
      _isBusy = true;
      _error = null;
    });

    final error = await actions.deleteShift(widget.shift!.id);

    if (!mounted) return;

    if (error != null) {
      setState(() {
        _isBusy = false;
        _error = error;
      });
      return;
    }

    Navigator.of(context).pop();

    SnackbarHelper.showSuccess(context, 'Shift deleted.');
  }

  @override
  Widget build(BuildContext context) {
    final owners = ref.watch(scheduleOwnersProvider);
    final teams = ref.watch(teamProvider.select((s) => s.teams));
    final responders = ref.watch(schedulableRespondersProvider);

    final today = parseDateKey(
      dateKey(AppClock.now().toUtc().add(phUtcOffset)),
    )!;

    // Length of the shift when both times are valid. Equal or earlier end
    // times mean the shift ends the next day (equal = 24 hours).
    int? lengthMinutes;
    var endsNextDay = false;
    final startMinutes = parseClockMinutes(_start);
    final endMinutes = parseClockMinutes(_end);

    if (startMinutes != null && endMinutes != null) {
      endsNextDay = endMinutes <= startMinutes;
      lengthMinutes = endsNextDay
          ? endMinutes - startMinutes + 1440
          : endMinutes - startMinutes;
    }

    return AppDialogShell(
      title: _isCreate ? 'Add Shift' : 'Edit Shift',
      subtitle: 'A work pattern that repeats. For one-off changes, use '
          'Add Exception.',
      icon: Icons.calendar_month_outlined,
      iconColor: AppColors.active,
      size: AppDialogSize.standard,
      closeEnabled: !_isBusy,
      actions: [
        if (!_isCreate)
          DialogButton.secondary(
            label: 'Delete',
            icon: Icons.delete_outline,
            tone: DialogTone.danger,
            onPressed: _isBusy ? null : _delete,
          ),
        DialogButton.quiet(
          label: 'Cancel',
          onPressed: _isBusy ? null : () => Navigator.of(context).pop(),
        ),
        DialogButton(
          label: _isCreate ? 'Add Shift' : 'Save Shift',
          busyLabel: 'Saving…',
          icon: Icons.check,
          busy: _isBusy,
          onPressed: _save,
        ),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // ---- who it belongs to ----
          if (_isCreate) ...[
            SegmentedButton<ShiftOwnerType>(
              segments: const [
                ButtonSegment(
                  value: ShiftOwnerType.team,
                  icon: Icon(Icons.groups_outlined),
                  label: Text('Team'),
                ),
                ButtonSegment(
                  value: ShiftOwnerType.responder,
                  icon: Icon(Icons.person_outline),
                  label: Text('Individual'),
                ),
              ],
              selected: {_ownerType},
              onSelectionChanged: _isBusy
                  ? null
                  : (selection) => setState(() {
                      _ownerType = selection.first;
                      _ownerId = null;
                    }),
            ),
            const SizedBox(height: 14),
            DropdownButtonFormField<String>(
              key: ValueKey(_ownerType),
              initialValue: _ownerId,
              isExpanded: true,
              decoration: InputDecoration(
                labelText: _ownerType == ShiftOwnerType.team
                    ? 'Team'
                    : 'Responder',
                prefixIcon: Icon(
                  _ownerType == ShiftOwnerType.team
                      ? Icons.groups_outlined
                      : Icons.person_outline,
                ),
                border: const OutlineInputBorder(),
              ),
              items: _ownerType == ShiftOwnerType.team
                  ? [
                      for (final t in teams)
                        DropdownMenuItem(value: t.id, child: Text(t.teamName)),
                    ]
                  : [
                      for (final r in responders)
                        DropdownMenuItem(
                          value: r.id,
                          child: Text(scheduleResponderName(r)),
                        ),
                    ],
              onChanged: _isBusy
                  ? null
                  : (value) => setState(() => _ownerId = value),
            ),
            if (_ownerType == ShiftOwnerType.team && teams.isEmpty)
              const Padding(
                padding: EdgeInsets.only(top: 8),
                child: Text(
                  'No teams yet. Create a team on the Responders tab first.',
                  style: TextStyle(fontSize: 12.5, color: AppColors.warning),
                ),
              ),
          ] else
            DialogField(
              label: 'Belongs to',
              value:
                  '${owners.label(_ownerType, _ownerId ?? '')} '
                  '(${_ownerType == ShiftOwnerType.team ? 'team' : 'individual'})',
            ),

          const SizedBox(height: 20),

          // ---- how it repeats ----
          const Text(
            'Repeats',
            style: TextStyle(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 8),
          SegmentedButton<ShiftPattern>(
            segments: const [
              ButtonSegment(
                value: ShiftPattern.weekly,
                icon: Icon(Icons.view_week_outlined),
                label: Text('Every week'),
              ),
              ButtonSegment(
                value: ShiftPattern.cycle,
                icon: Icon(Icons.autorenew),
                label: Text('Rotating cycle'),
              ),
            ],
            selected: {_pattern},
            onSelectionChanged: _isBusy
                ? null
                : (selection) => setState(() {
                    _pattern = selection.first;
                    _error = null;
                  }),
          ),
          const SizedBox(height: 16),

          if (_pattern == ShiftPattern.weekly) ...[
            // ---- days ----
            const Text(
              'Days the shift starts',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (var d = 1; d <= 7; d++)
                  FilterChip(
                    label: Text(kWeekdayShort[d - 1]),
                    selected: _days.contains(d),
                    onSelected: _isBusy
                        ? null
                        : (selected) => setState(() {
                            if (selected) {
                              _days.add(d);
                            } else {
                              _days.remove(d);
                            }
                          }),
                  ),
              ],
            ),
            Row(
              children: [
                TextButton(
                  onPressed: _isBusy
                      ? null
                      : () => setState(() => _days = {1, 2, 3, 4, 5}),
                  child: const Text('Weekdays'),
                ),
                TextButton(
                  onPressed: _isBusy
                      ? null
                      : () => setState(() => _days = {1, 2, 3, 4, 5, 6, 7}),
                  child: const Text('Every day'),
                ),
                TextButton(
                  onPressed: _isBusy ? null : () => setState(() => _days = {}),
                  child: const Text('Clear'),
                ),
              ],
            ),
          ] else ...[
            // ---- rotating cycle ----
            const Text(
              'Days in the cycle',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                IconButton.outlined(
                  tooltip: 'Shorter cycle',
                  icon: const Icon(Icons.remove),
                  onPressed: _isBusy || _cycleLength <= kMinCycleDays
                      ? null
                      : () => setState(() {
                          _cycleLength--;
                          _cycleWork.removeWhere((d) => d > _cycleLength);
                        }),
                ),
                SizedBox(
                  width: 100,
                  child: Center(
                    child: Text(
                      '$_cycleLength days',
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
                IconButton.outlined(
                  tooltip: 'Longer cycle',
                  icon: const Icon(Icons.add),
                  onPressed: _isBusy || _cycleLength >= kMaxCycleDays
                      ? null
                      : () => setState(() => _cycleLength++),
                ),
              ],
            ),
            const SizedBox(height: 14),
            const Text(
              'Work days in the cycle',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (var d = 1; d <= _cycleLength; d++)
                  FilterChip(
                    label: Text('Day $d'),
                    selected: _cycleWork.contains(d),
                    onSelected: _isBusy
                        ? null
                        : (selected) => setState(() {
                            if (selected) {
                              _cycleWork.add(d);
                            } else {
                              _cycleWork.remove(d);
                            }
                          }),
                  ),
              ],
            ),
            const SizedBox(height: 14),
            ScheduleDateField(
              label: 'Cycle starts on (its day 1)',
              value: _cycleStart,
              hint: 'Select the first day',
              enabled: !_isBusy,
              firstDate: today.subtract(const Duration(days: 365)),
              lastDate: today.add(const Duration(days: 365 * 3)),
              onChanged: (v) => setState(() => _cycleStart = v),
            ),
            const SizedBox(height: 6),
            Text(
              _cycleWork.isEmpty
                  ? 'Pick which days of the cycle are work days.'
                  : '${cycleSummary(_cycleLength, _cycleWork.toList())}, '
                        'repeating from the start date. To stagger teams, '
                        'give each team the same cycle and start each one '
                        'a day later.',
              style: const TextStyle(fontSize: 12.5, color: AppColors.text2),
            ),
          ],

          const SizedBox(height: 12),

          // ---- times ----
          Row(
            children: [
              Expanded(
                child: ScheduleTimeField(
                  label: 'Shift starts',
                  value: _start,
                  enabled: !_isBusy,
                  onChanged: (v) => setState(() => _start = v),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: ScheduleTimeField(
                  label: 'Shift ends',
                  value: _end,
                  enabled: !_isBusy,
                  onChanged: (v) => setState(() => _end = v),
                ),
              ),
            ],
          ),
          if (lengthMinutes != null) ...[
            const SizedBox(height: 12),
            DialogCallout(
              tone: DialogTone.info,
              message:
                  '${durationLabel(lengthMinutes)} shift, '
                  '${timesLabel(_start, _end)}'
                  '${endsNextDay ? '. It ends the next day.' : '.'}',
            ),
          ],

          const SizedBox(height: 20),

          // ---- optional effective range ----
          const Text(
            'Only between these dates (optional)',
            style: TextStyle(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: ScheduleDateField(
                  label: 'Starts on',
                  value: _from,
                  hint: 'No start date',
                  enabled: !_isBusy,
                  clearable: true,
                  firstDate: today.subtract(const Duration(days: 365)),
                  lastDate: today.add(const Duration(days: 365 * 3)),
                  onChanged: (v) => setState(() => _from = v),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: ScheduleDateField(
                  label: 'Ends on',
                  value: _until,
                  hint: 'No end date',
                  enabled: !_isBusy,
                  clearable: true,
                  firstDate: today.subtract(const Duration(days: 365)),
                  lastDate: today.add(const Duration(days: 365 * 3)),
                  onChanged: (v) => setState(() => _until = v),
                ),
              ),
            ],
          ),

          if (_error != null) ...[
            const SizedBox(height: 16),
            DialogCallout(tone: DialogTone.danger, message: _error!),
          ],
        ],
      ),
    );
  }
}
