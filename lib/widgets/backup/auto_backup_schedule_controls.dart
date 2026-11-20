import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/models/backup/backup_status.dart';
import '/providers/backup_provider.dart';
import '/state/backup_state.dart';
import '/utils/app_colors.dart';
import '/utils/snackbar_helper.dart';
import '/widgets/common/dialog_kit.dart';

/// The two controls of the daily automatic backup, shown on Backup & Restore
/// in BOTH dashboards:
///
///  * a switch that turns it on or off;
///  * the time of day (Philippine time, by the dashboard clock) it runs at.
///
/// Both are saved by the setBackupSchedule Cloud Function on the scope's
/// `backup_status` document, so they persist across sessions, devices and
/// reloads and are per scope: the whole system for a Super Admin, one
/// station for a dispatcher. This widget only shows what the (live) status
/// holds; the switch and the time change when the save has gone through.
class AutoBackupScheduleControls extends ConsumerWidget {
  const AutoBackupScheduleControls({super.key, required this.status});

  final BackupStatus status;

  Future<void> _toggle(
    BuildContext context,
    WidgetRef ref,
    bool enable,
  ) async {
    if (!enable) {
      final confirmed = await showConfirmDialog(
        context,
        title: 'Turn Off Automatic Backups?',
        message: 'Nothing will be saved on its own any more. Backups you '
            'make yourself with "Back Up Now" still work, and the ones '
            'already saved are kept.',
        confirmLabel: 'Turn Off',
        cancelLabel: 'Keep It On',
        tone: DialogTone.warning,
        icon: Icons.pause_circle_outline,
      );

      if (!confirmed || !context.mounted) return;
    }

    final error = await ref
        .read(backupViewModelProvider.notifier)
        .setAutoBackupEnabled(enable);

    if (!context.mounted) return;

    if (error != null) {
      SnackbarHelper.showError(context, error);
    } else {
      SnackbarHelper.showSuccess(
        context,
        enable ? 'Automatic backups are on.' : 'Automatic backups are off.',
      );
    }
  }

  Future<void> _pickTime(BuildContext context, WidgetRef ref) async {
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(
        hour: status.scheduledHour,
        minute: status.scheduledMinute,
      ),
      helpText: 'DAILY BACKUP TIME (PHILIPPINE TIME)',
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: false),
        child: child!,
      ),
    );

    if (picked == null || !context.mounted) return;

    if (picked.hour == status.scheduledHour &&
        picked.minute == status.scheduledMinute) {
      return;
    }

    final error = await ref
        .read(backupViewModelProvider.notifier)
        .setAutoBackupTime(picked.hour, picked.minute);

    if (!context.mounted) return;

    if (error != null) {
      SnackbarHelper.showError(context, error);
    } else {
      SnackbarHelper.showSuccess(
        context,
        'Daily backup time set to '
        '${BackupStatus.formatTime(picked.hour, picked.minute)}.',
      );
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(backupViewModelProvider);
    final saving = state.busy == BackupBusy.savingSchedule;
    final enabled = status.autoEnabled;

    return Wrap(
      spacing: 28,
      runSpacing: 14,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Switch(
              value: enabled,
              onChanged:
                  state.isBusy ? null : (on) => _toggle(context, ref, on),
            ),
            const SizedBox(width: 8),
            Text(
              enabled ? 'Automatic backup is on' : 'Automatic backup is off',
              style: const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: AppColors.text1,
              ),
            ),
            if (saving) ...[
              const SizedBox(width: 10),
              const SizedBox(
                width: 14,
                height: 14,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            ],
          ],
        ),
        SizedBox(
          width: 230,
          child: InkWell(
            borderRadius: BorderRadius.circular(4),
            onTap: enabled && !state.isBusy
                ? () => _pickTime(context, ref)
                : null,
            child: InputDecorator(
              decoration: InputDecoration(
                labelText: 'Daily backup time',
                helperText: enabled ? 'Philippine time' : 'Turn on to set',
                prefixIcon: const Icon(Icons.schedule),
                suffixIcon: const Icon(Icons.edit_outlined, size: 18),
                border: const OutlineInputBorder(),
                enabled: enabled,
                isDense: true,
              ),
              child: Text(
                status.timeLabel,
                style: TextStyle(
                  fontSize: 15,
                  color: enabled ? AppColors.text1 : AppColors.text3,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
