import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '/utils/app_colors.dart';
import '/utils/schedule_time.dart';
import '/widgets/common/app_dialog.dart';
import '/widgets/common/dialog_kit.dart';

/// A tap-to-pick 24-hour time ("HH:mm"). An empty [value] shows [hint].
class ScheduleTimeField extends StatelessWidget {
  final String label;
  final String value;
  final String hint;
  final bool enabled;
  final ValueChanged<String> onChanged;

  const ScheduleTimeField({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
    this.hint = 'Select time',
    this.enabled = true,
  });

  Future<void> _pick(BuildContext context) async {
    final minutes = parseClockMinutes(value);
    final initial = minutes == null
        ? const TimeOfDay(hour: 8, minute: 0)
        : TimeOfDay(hour: minutes ~/ 60, minute: minutes % 60);

    final picked = await showTimePicker(
      context: context,
      initialTime: initial,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true),
        child: child!,
      ),
    );

    if (picked != null) onChanged(formatClock(picked.hour * 60 + picked.minute));
  }

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(4),
      onTap: enabled ? () => _pick(context) : null,
      child: InputDecorator(
        decoration: InputDecoration(
          labelText: label,
          prefixIcon: const Icon(Icons.schedule),
          border: const OutlineInputBorder(),
          enabled: enabled,
        ),
        child: Text(
          value.isEmpty ? hint : value,
          style: TextStyle(
            fontSize: 15,
            color: value.isEmpty ? AppColors.text3 : AppColors.text1,
          ),
        ),
      ),
    );
  }
}

/// A tap-to-pick calendar date ("yyyy-MM-dd"). An empty [value] shows [hint];
/// when [clearable] a clear button resets it to empty.
class ScheduleDateField extends StatelessWidget {
  final String label;
  final String value;
  final String hint;
  final bool enabled;
  final bool clearable;
  final DateTime firstDate;
  final DateTime lastDate;
  final ValueChanged<String> onChanged;

  const ScheduleDateField({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
    required this.firstDate,
    required this.lastDate,
    this.hint = 'Select date',
    this.enabled = true,
    this.clearable = false,
  });

  Future<void> _pick(BuildContext context) async {
    final current = parseDateKey(value);
    var initial = current ?? firstDate;

    if (initial.isBefore(firstDate)) initial = firstDate;
    if (initial.isAfter(lastDate)) initial = lastDate;

    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: firstDate,
      lastDate: lastDate,
    );

    if (picked != null) onChanged(dateKey(picked));
  }

  @override
  Widget build(BuildContext context) {
    final date = parseDateKey(value);

    return InkWell(
      borderRadius: BorderRadius.circular(4),
      onTap: enabled ? () => _pick(context) : null,
      child: InputDecorator(
        decoration: InputDecoration(
          labelText: label,
          prefixIcon: const Icon(Icons.calendar_today_outlined),
          border: const OutlineInputBorder(),
          enabled: enabled,
          suffixIcon: clearable && value.isNotEmpty && enabled
              ? IconButton(
                  tooltip: 'Clear',
                  icon: const Icon(Icons.close, size: 18),
                  onPressed: () => onChanged(''),
                )
              : null,
        ),
        child: Text(
          date == null ? hint : DateFormat('EEE, MMM d, y').format(date),
          style: TextStyle(
            fontSize: 15,
            color: date == null ? AppColors.text3 : AppColors.text1,
          ),
        ),
      ),
    );
  }
}

/// "Mon, Nov 9" for a stored "yyyy-MM-dd"; the raw value if it cannot be read.
String scheduleDateLabel(String value) {
  final date = parseDateKey(value);

  return date == null ? value : DateFormat('EEE, MMM d').format(date);
}

/// A yes/no confirmation before a schedule entry is deleted.
Future<bool> confirmScheduleDelete(
  BuildContext context, {
  required String title,
  required String message,
  required String confirmLabel,
}) async {
  final confirmed = await showAppDialog<bool>(
    context: context,
    builder: (dialogContext) => AppDialogShell(
      title: title,
      icon: Icons.delete_outline,
      iconColor: AppColors.error,
      size: AppDialogSize.compact,
      actions: [
        DialogButton.quiet(
          label: 'Cancel',
          onPressed: () => Navigator.of(dialogContext).pop(false),
        ),
        DialogButton(
          label: confirmLabel,
          icon: Icons.delete_outline,
          tone: DialogTone.danger,
          onPressed: () => Navigator.of(dialogContext).pop(true),
        ),
      ],
      child: Text(message),
    ),
  );

  return confirmed ?? false;
}
