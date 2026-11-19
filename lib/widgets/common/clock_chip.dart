import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '/providers/clock_provider.dart';
import '/services/clock/app_clock.dart';
import '/utils/app_colors.dart';
import 'app_dialog.dart';
import 'dialog_kit.dart';

/// The app's date and time, shown in the dashboard header. Tapping it opens
/// the "App date & time" dialog. Turns amber while a custom time is in use so
/// it is never silent.
class ClockChip extends ConsumerStatefulWidget {
  /// True when the signed-in person can change the shared clock (Dispatchers
  /// and Super Admins). Otherwise the dialog is read-only.
  const ClockChip({super.key, this.canEdit = false, this.onDark = false});

  final bool canEdit;

  /// True on the dark glass header of the Dispatcher Dashboard.
  final bool onDark;

  @override
  ConsumerState<ClockChip> createState() => _ClockChipState();
}

class _ClockChipState extends ConsumerState<ClockChip> {
  Timer? _ticker;

  @override
  void initState() {
    super.initState();

    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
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
    final custom = ref.watch(clockProvider.select((s) => s.settings.isCustom));
    final showText = MediaQuery.sizeOf(context).width >= 900;

    final accent = custom
        ? AppColors.warning
        : (widget.onDark ? const Color(0xFFB3B3B3) : AppColors.text2);
    final label = DateFormat('MMM d, h:mm a').format(AppClock.now());

    return Tooltip(
      message: custom
          ? 'A custom date & time is in use for everyone. Click for details.'
          : 'App date & time. Click for details.',
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          onTap: () => showClockSettingsDialog(context, canEdit: widget.canEdit),
          child: Container(
            padding: EdgeInsets.symmetric(
              horizontal: showText ? 12 : 9,
              vertical: 9,
            ),
            decoration: BoxDecoration(
              color: custom
                  ? AppColors.warningBg
                  : (widget.onDark ? const Color(0xE60A0F1D) : AppColors.dashBg),
              borderRadius: BorderRadius.circular(999),
              border: Border.all(
                color: custom
                    ? AppColors.warning
                    : (widget.onDark
                        ? const Color(0xFF232A3B)
                        : AppColors.border),
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.schedule_rounded, size: 17, color: accent),
                if (showText) ...[
                  const SizedBox(width: 7),
                  Text(
                    custom ? 'Custom  ·  $label' : label,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: custom
                          ? AppColors.warning
                          : (widget.onDark
                              ? const Color(0xFFF2F2F2)
                              : AppColors.text1),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

Future<void> showClockSettingsDialog(
  BuildContext context, {
  required bool canEdit,
}) {
  return showAppDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _ClockSettingsDialog(canEdit: canEdit),
  );
}

class _ClockSettingsDialog extends ConsumerStatefulWidget {
  const _ClockSettingsDialog({required this.canEdit});

  final bool canEdit;

  @override
  ConsumerState<_ClockSettingsDialog> createState() =>
      _ClockSettingsDialogState();
}

class _ClockSettingsDialogState extends ConsumerState<_ClockSettingsDialog> {
  late ClockMode _mode;
  late DateTime _date;
  late TimeOfDay _time;
  late bool _keepRunning;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();

    final settings = ref.read(clockProvider).settings;
    final now = AppClock.now();

    _mode = settings.mode;
    _date = DateTime(now.year, now.month, now.day);
    _time = TimeOfDay(hour: now.hour, minute: now.minute);
    _keepRunning = !settings.isFrozen;
  }

  DateTime get _chosen => DateTime(
        _date.year,
        _date.month,
        _date.day,
        _time.hour,
        _time.minute,
      );

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2020),
      lastDate: DateTime(2100),
    );

    if (picked != null) setState(() => _date = picked);
  }

  Future<void> _pickTime() async {
    final picked = await showTimePicker(context: context, initialTime: _time);

    if (picked != null) setState(() => _time = picked);
  }

  Future<void> _apply() async {
    final controller = ref.read(clockProvider.notifier);

    setState(() {
      _saving = true;
      _error = null;
    });

    try {
      if (_mode == ClockMode.custom) {
        await controller.setCustomTime(_chosen, keepRunning: _keepRunning);
      } else {
        await controller.useNetworkTime();
      }

      if (mounted) Navigator.of(context).pop();
    } catch (_) {
      if (!mounted) return;

      setState(() {
        _saving = false;
        _error = 'Could not save the change. Check your connection and try '
            'again.';
      });
    }
  }

  /// One click back to the server's real time, without touching the pickers.
  Future<void> _resetToRealTime() async {
    setState(() {
      _mode = ClockMode.network;
      _saving = true;
      _error = null;
    });

    try {
      await ref.read(clockProvider.notifier).useNetworkTime();

      if (mounted) Navigator.of(context).pop();
    } catch (_) {
      if (!mounted) return;

      setState(() {
        _saving = false;
        _error = 'Could not reset the clock. Check your connection and try '
            'again.';
      });
    }
  }

  String _syncLine(ClockState state) {
    switch (state.syncStatus) {
      case ClockSyncStatus.syncing:
        return 'Checking the server time…';
      case ClockSyncStatus.failed:
        return 'Could not reach the server, so the device clock is being '
            'used for now.';
      case ClockSyncStatus.idle:
        return 'Waiting for the first check.';
      case ClockSyncStatus.synced:
        final seconds = (state.networkOffsetMs / 1000).round();

        if (seconds.abs() < 2) {
          return 'In sync with the server. This device\'s clock is accurate.';
        }

        final minutes = seconds.abs() >= 120
            ? '${(seconds.abs() / 60).round()} min'
            : '${seconds.abs()} s';

        return 'In sync with the server. This device\'s clock is '
            '$minutes ${seconds > 0 ? 'behind' : 'ahead'}.';
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(clockProvider);
    final isCustom = _mode == ClockMode.custom;

    return AppDialogShell(
      title: 'App date & time',
      subtitle: 'Shared by everyone using the dashboards',
      icon: Icons.schedule_rounded,
      iconColor: AppColors.brand,
      size: AppDialogSize.standard,
      closeEnabled: !_saving,
      actions: widget.canEdit
          ? [
              if (state.settings.isCustom)
                DialogButton.quiet(
                  label: 'Reset to real time',
                  icon: Icons.restore_rounded,
                  onPressed: _saving ? null : _resetToRealTime,
                ),
              DialogButton.quiet(
                label: 'Cancel',
                onPressed: _saving ? null : () => Navigator.of(context).pop(),
              ),
              DialogButton(
                label: 'Apply to everyone',
                icon: Icons.check_rounded,
                busy: _saving,
                busyLabel: 'Saving…',
                onPressed: _apply,
              ),
            ]
          : [
              DialogButton(
                label: 'Close',
                onPressed: () => Navigator.of(context).pop(),
              ),
            ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Now: ${DateFormat('EEEE, MMM d, y  ·  h:mm:ss a').format(AppClock.now())}',
            style: const TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w600,
              color: AppColors.text1,
            ),
          ),
          const SizedBox(height: 16),
          if (!widget.canEdit)
            Text(
              state.settings.isCustom
                  ? 'A custom date and time is set. Every dashboard and '
                      'the scheduled background jobs follow it until it is '
                      'switched back to network time.'
                  : 'Using the server\'s clock, so a wrong date or time on '
                      'this device does not matter.\n\n${_syncLine(state)}',
              style: const TextStyle(
                fontSize: 13.5,
                height: 1.5,
                color: AppColors.text2,
              ),
            ),
          if (widget.canEdit)
          SizedBox(
            width: double.infinity,
            child: SegmentedButton<ClockMode>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(
                  value: ClockMode.network,
                  icon: Icon(Icons.cloud_done_outlined, size: 18),
                  label: Text('Network time'),
                ),
                ButtonSegment(
                  value: ClockMode.custom,
                  icon: Icon(Icons.edit_calendar_outlined, size: 18),
                  label: Text('Custom'),
                ),
              ],
              selected: {_mode},
              onSelectionChanged: (s) => setState(() => _mode = s.first),
            ),
          ),
          if (widget.canEdit) const SizedBox(height: 16),
          if (widget.canEdit && !isCustom)
            Text(
              'Uses the server\'s clock, so a wrong date or time on this '
              'device does not matter.\n\n${_syncLine(state)}',
              style: const TextStyle(
                fontSize: 13.5,
                height: 1.5,
                color: AppColors.text2,
              ),
            )
          else if (widget.canEdit) ...[
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _pickDate,
                    icon: const Icon(Icons.calendar_today_outlined, size: 18),
                    label: Text(DateFormat('MMM d, y').format(_date)),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _pickTime,
                    icon: const Icon(Icons.access_time_rounded, size: 18),
                    label: Text(_time.format(context)),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: _keepRunning,
              onChanged: (v) => setState(() => _keepRunning = v),
              title: const Text('Keep the clock running'),
              subtitle: Text(
                _keepRunning
                    ? 'Time moves forward from the date and time above.'
                    : 'Time stays stopped at the date and time above.',
              ),
            ),
          ],
          if (widget.canEdit && isCustom) ...[
            const SizedBox(height: 12),
            const DialogCallout(
              tone: DialogTone.warning,
              message: 'This changes the date and time for every dispatcher '
                  'and Super Admin, and for the scheduled duty-schedule and '
                  'alert jobs. The change is recorded in the audit log.',
            ),
          ],
          if (_error != null) ...[
            const SizedBox(height: 12),
            DialogCallout(tone: DialogTone.danger, message: _error!),
          ],
          const SizedBox(height: 12),
          const DialogCallout(
            tone: DialogTone.info,
            message: 'Follows the shared clock: the dashboards, the duty '
                'schedule, unverified-account alerts and the verification '
                'digest. Times saved to the database, sign-in and session '
                'security, suspensions and the Super Admin handover wait '
                'always use real time.',
          ),
        ],
      ),
    );
  }
}
