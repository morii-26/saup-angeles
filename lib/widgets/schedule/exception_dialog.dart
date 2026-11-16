import 'package:flutter/material.dart';
import '/services/clock/app_clock.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/enum/shift_exception_type.dart';
import '/enum/shift_owner_type.dart';
import '/models/responder_model.dart';
import '/models/team_model.dart';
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

/// A one-off change for one date: leave, an extra shift, overtime, or a swap
/// (one owner hands a shift to another). The date is the day the affected
/// shift STARTS.
class ExceptionDialog extends ConsumerStatefulWidget {
  /// Which kind is selected when the dialog opens.
  final ShiftExceptionType initialType;

  const ExceptionDialog({
    super.key,
    this.initialType = ShiftExceptionType.leave,
  });

  @override
  ConsumerState<ExceptionDialog> createState() => _ExceptionDialogState();
}

class _ExceptionDialogState extends ConsumerState<ExceptionDialog> {
  late ShiftExceptionType _type;
  ShiftOwnerType _ownerType = ShiftOwnerType.team;
  String? _ownerId;
  String? _coverId; // swap only: who takes the shift
  String _date = '';
  String _start = '';
  String _end = '';
  final _noteController = TextEditingController();

  bool _isBusy = false;
  String? _error;

  @override
  void initState() {
    super.initState();

    _type = widget.initialType;
  }

  @override
  void dispose() {
    _noteController.dispose();
    super.dispose();
  }

  bool get _isSwap => _type == ShiftExceptionType.swap;

  bool get _needsStart =>
      _type == ShiftExceptionType.extra || _type == ShiftExceptionType.swap;

  bool get _needsEnd => _type != ShiftExceptionType.leave;

  /// Fills the swap's times from the giver's shift on that weekday, when the
  /// dispatcher has not typed any yet. Best effort only.
  void _suggestSwapTimes() {
    if (!_isSwap || _start.isNotEmpty || _end.isNotEmpty) return;

    final date = parseDateKey(_date);

    if (date == null || _ownerId == null) return;

    final shifts = ref.read(shiftsProvider).value ?? const [];

    for (final s in shifts) {
      if (s.ownerType == _ownerType &&
          s.ownerID == _ownerId &&
          s.runsOn(date)) {
        _start = s.startTime;
        _end = s.endTime;
        return;
      }
    }
  }

  Future<void> _save() async {
    if (_isBusy) return;

    if (_ownerId == null || _ownerId!.isEmpty) {
      setState(() => _error = 'Pick a team or a responder.');
      return;
    }

    if (_isSwap && (_coverId == null || _coverId!.isEmpty)) {
      setState(() => _error = 'Pick who covers the shift.');
      return;
    }

    final problem = validateExceptionInput(
      type: _isSwap ? ShiftExceptionType.extra : _type,
      date: _date,
      startTime: _start,
      endTime: _end,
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

    final note = _noteController.text.trim();

    final error = _isSwap
        ? await actions.createSwap(
            ownerType: _ownerType,
            fromOwnerId: _ownerId!,
            toOwnerId: _coverId!,
            date: _date,
            startTime: _start,
            endTime: _end,
            note: note,
          )
        : await actions.createException(
            ownerType: _ownerType,
            ownerId: _ownerId!,
            type: _type,
            date: _date,
            startTime: _start,
            endTime: _end,
            note: note,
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
      _isSwap ? 'Swap saved.' : '${exceptionTypeLabel(_type)} saved.',
    );
  }

  List<DropdownMenuItem<String>> _ownerItems(
    List<TeamModel> teams,
    List<ResponderModel> responders,
  ) {
    if (_ownerType == ShiftOwnerType.team) {
      return [
        for (final t in teams)
          DropdownMenuItem<String>(value: t.id, child: Text(t.teamName)),
      ];
    }

    return [
      for (final r in responders)
        DropdownMenuItem<String>(
          value: r.id,
          child: Text(scheduleResponderName(r)),
        ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final teams = ref.watch(teamProvider.select((s) => s.teams));
    final responders = ref.watch(schedulableRespondersProvider);
    final items = _ownerItems(teams, responders);

    final today = parseDateKey(
      dateKey(AppClock.now().toUtc().add(phUtcOffset)),
    )!;

    final label = _ownerType == ShiftOwnerType.team ? 'Team' : 'Responder';

    return AppDialogShell(
      title: 'Add Exception',
      subtitle: 'A one-off change to the weekly schedule, for one date.',
      icon: Icons.event_busy_outlined,
      iconColor: AppColors.warning,
      size: AppDialogSize.standard,
      closeEnabled: !_isBusy,
      actions: [
        DialogButton.quiet(
          label: 'Cancel',
          onPressed: _isBusy ? null : () => Navigator.of(context).pop(),
        ),
        DialogButton(
          label: 'Save',
          busyLabel: 'Saving…',
          icon: Icons.check,
          busy: _isBusy,
          onPressed: _save,
        ),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // ---- kind ----
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final type in ShiftExceptionType.values)
                ChoiceChip(
                  label: Text(
                    type == ShiftExceptionType.swap
                        ? 'Swap'
                        : exceptionTypeLabel(type),
                  ),
                  selected: _type == type,
                  onSelected: _isBusy
                      ? null
                      : (_) => setState(() {
                          _type = type;
                          _error = null;
                          if (type == ShiftExceptionType.leave) {
                            _start = '';
                            _end = '';
                          }
                          _suggestSwapTimes();
                        }),
                ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            switch (_type) {
              ShiftExceptionType.leave =>
                'Not working the shift that starts on this date.',
              ShiftExceptionType.extra =>
                'Working an additional window on this date.',
              ShiftExceptionType.overtime =>
                'The shift that starts on this date runs later than normal.',
              ShiftExceptionType.swap =>
                'One gives the shift away and another covers it.',
            },
            style: const TextStyle(fontSize: 12.5, color: AppColors.text2),
          ),

          const SizedBox(height: 18),

          // ---- who ----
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
                    _coverId = null;
                  }),
          ),
          const SizedBox(height: 14),
          DropdownButtonFormField<String>(
            key: ValueKey('owner-$_ownerType-$_type'),
            initialValue: _ownerId,
            isExpanded: true,
            decoration: InputDecoration(
              labelText: _isSwap ? '$label giving the shift away' : label,
              prefixIcon: Icon(
                _ownerType == ShiftOwnerType.team
                    ? Icons.groups_outlined
                    : Icons.person_outline,
              ),
              border: const OutlineInputBorder(),
            ),
            items: items,
            onChanged: _isBusy
                ? null
                : (value) => setState(() {
                    _ownerId = value;
                    _suggestSwapTimes();
                  }),
          ),
          if (_isSwap) ...[
            const SizedBox(height: 14),
            DropdownButtonFormField<String>(
              key: ValueKey('cover-$_ownerType-$_ownerId'),
              initialValue: _coverId,
              isExpanded: true,
              decoration: InputDecoration(
                labelText: '$label covering the shift',
                prefixIcon: const Icon(Icons.swap_horiz),
                border: const OutlineInputBorder(),
              ),
              items: [
                for (final item in items)
                  if (item.value != _ownerId) item,
              ],
              onChanged: _isBusy
                  ? null
                  : (value) => setState(() => _coverId = value),
            ),
          ],

          const SizedBox(height: 14),

          // ---- when ----
          ScheduleDateField(
            label: _isSwap || _type == ShiftExceptionType.overtime
                ? 'Date the shift starts'
                : 'Date',
            value: _date,
            enabled: !_isBusy,
            firstDate: today,
            lastDate: today.add(const Duration(days: 365 * 2)),
            onChanged: (v) => setState(() {
              _date = v;
              _suggestSwapTimes();
            }),
          ),
          if (_needsEnd) ...[
            const SizedBox(height: 14),
            Row(
              children: [
                if (_needsStart) ...[
                  Expanded(
                    child: ScheduleTimeField(
                      label: _isSwap ? 'Shift starts' : 'Starts',
                      value: _start,
                      enabled: !_isBusy,
                      onChanged: (v) => setState(() => _start = v),
                    ),
                  ),
                  const SizedBox(width: 12),
                ],
                Expanded(
                  child: ScheduleTimeField(
                    label: _type == ShiftExceptionType.overtime
                        ? 'New end time'
                        : (_isSwap ? 'Shift ends' : 'Ends'),
                    value: _end,
                    enabled: !_isBusy,
                    onChanged: (v) => setState(() => _end = v),
                  ),
                ),
              ],
            ),
          ],

          const SizedBox(height: 14),
          TextField(
            controller: _noteController,
            enabled: !_isBusy,
            maxLength: 120,
            decoration: const InputDecoration(
              labelText: 'Note (optional)',
              prefixIcon: Icon(Icons.notes_outlined),
              border: OutlineInputBorder(),
            ),
          ),

          if (_error != null) ...[
            const SizedBox(height: 8),
            DialogCallout(tone: DialogTone.danger, message: _error!),
          ],
        ],
      ),
    );
  }
}
