import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/models/backup/backup_audience.dart';
import '/models/backup/backup_record.dart';
import '/providers/backup_provider.dart';
import '/state/backup_state.dart';
import '/utils/admin/date_format.dart';
import '/utils/app_colors.dart';
import '/utils/backup_format.dart';
import '/utils/snackbar_helper.dart';
import '/widgets/backup/auto_backup_status_card.dart';
import '/widgets/backup/restore_backup_dialog.dart';
import '/widgets/common/app_dialog.dart';
import '/widgets/common/dialog_kit.dart';
import '/widgets/common/styled_data_table.dart';
import '/utils/glass_dashboard_theme.dart';

/// Backup & Restore, shared by both dashboards.
///
///  * Super Admin: back up and restore reports AND audit logs (whole system).
///  * Dispatcher: back up and restore reports of their own station only.
///
/// The work is done by the createBackup / restoreBackup Cloud Functions
/// (functions/backup.js); this screen only asks and shows the result.
class BackupRestoreView extends ConsumerStatefulWidget {
  final BackupAudience audience;

  const BackupRestoreView({super.key, required this.audience});

  @override
  ConsumerState<BackupRestoreView> createState() => _BackupRestoreViewState();
}

class _BackupRestoreViewState extends ConsumerState<BackupRestoreView> {
  late final Set<BackupPart> _parts = {...widget.audience.allowedParts};

  Future<void> _create() async {
    final error =
        await ref.read(backupViewModelProvider.notifier).createBackup(_parts);

    if (!mounted) return;

    if (error == null) {
      SnackbarHelper.showSuccess(context, 'Backup saved.');
    } else {
      SnackbarHelper.showError(context, error);
    }
  }

  Future<void> _download(BackupRecord backup) async {
    final error =
        await ref.read(backupViewModelProvider.notifier).download(backup);

    if (!mounted || error == null) return;
    SnackbarHelper.showError(context, error);
  }

  Future<void> _delete(BackupRecord backup) async {
    final confirmed = await showConfirmDialog(
      context,
      title: 'Delete This Backup?',
      message: 'The saved copy from ${formatDateTime(backup.createdAt)} will '
          'be removed for good. Your live reports and audit logs are not '
          'affected.',
      confirmLabel: 'Delete Backup',
      cancelLabel: 'Keep It',
      tone: DialogTone.danger,
      icon: Icons.delete_outline,
    );

    if (!confirmed || !mounted) return;

    final error =
        await ref.read(backupViewModelProvider.notifier).delete(backup);

    if (!mounted) return;

    if (error == null) {
      SnackbarHelper.showSuccess(context, 'Backup deleted.');
    } else {
      SnackbarHelper.showError(context, error);
    }
  }

  Future<void> _restore(BackupRecord backup) {
    return showAppDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => RestoreBackupDialog(
        backup: backup,
        allowedParts: widget.audience.allowedParts,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final audience = widget.audience;

    if (!audience.isUsable) {
      return const Align(
        alignment: Alignment.topCenter,
        child: Padding(
          padding: EdgeInsets.all(28),
          child: DialogCallout(
            tone: DialogTone.warning,
            title: 'Backups are not available',
            message: 'No agency is assigned to your account yet. Ask a Super '
                'Admin to assign one.',
          ),
        ),
      );
    }

    final backups = ref.watch(backupListProvider(audience));
    final busy = ref.watch(backupViewModelProvider);

    return SingleChildScrollView(
      padding: const EdgeInsets.all(28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          DialogCallout(
            tone: DialogTone.info,
            title: 'How backups work',
            message: audience.isSuperAdmin
                ? 'A backup is a saved copy of the reports (and, if you '
                    'choose, the audit logs) of every station. One is also '
                    'saved automatically every day, at the time you choose '
                    'below, unless you turn that off. Restoring '
                    'brings deleted records back, together with the photos, '
                    'videos and audio attached to them. Those files are '
                    'saved inside the backup, so they come back even if '
                    'the original link stops working.'
                : 'A backup is a saved copy of your station\'s reports and '
                    'the responses your station made to them. One is also '
                    'saved automatically every day, at the time you choose '
                    'below, unless you turn that off. Restoring '
                    'brings deleted records back, together with the photos, '
                    'videos and audio attached to them. Those files are '
                    'saved inside the backup, so they come back even if '
                    'the original link stops working.',
          ),
          const SizedBox(height: 16),
          AutoBackupStatusCard(audience: audience),
          const SizedBox(height: 16),
          _Card(
            title: 'Create a backup',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (audience.isSuperAdmin)
                  for (final part in audience.allowedParts)
                    CheckboxListTile(
                      value: _parts.contains(part),
                      contentPadding: EdgeInsets.zero,
                      controlAffinity: ListTileControlAffinity.leading,
                      title: Text(part.label),
                      subtitle: Text(part.description),
                      onChanged: busy.isBusy
                          ? null
                          : (on) => setState(() {
                                on == true
                                    ? _parts.add(part)
                                    : _parts.remove(part);
                              }),
                    )
                else
                  const Text(
                    'Your station\'s reports and responses.',
                    style: TextStyle(fontSize: 13, color: AppColors.text2),
                  ),
                const SizedBox(height: 12),
                DialogButton(
                  label: 'Back Up Now',
                  busyLabel: 'Backing up...',
                  icon: Icons.backup_outlined,
                  busy: busy.busy == BackupBusy.creating,
                  onPressed:
                      busy.isBusy || _parts.isEmpty ? null : _create,
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          _Card(
            title: 'Saved backups',
            child: backups.when(
              loading: () => const Padding(
                padding: EdgeInsets.all(24),
                child: Center(child: CircularProgressIndicator()),
              ),
              error: (_, __) => const DialogCallout(
                tone: DialogTone.danger,
                message: 'The list of backups could not be loaded.',
              ),
              data: (list) => list.isEmpty
                  ? const Padding(
                      padding: EdgeInsets.symmetric(vertical: 24),
                      child: Text(
                        'No backups yet. Use "Back Up Now" to save your '
                        'first one.',
                        style: TextStyle(color: AppColors.text2),
                      ),
                    )
                  : _BackupTable(
                      backups: list,
                      showSource: audience.isSuperAdmin,
                      busy: busy,
                      onDownload: _download,
                      onRestore: _restore,
                      onDelete: _delete,
                    ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Card extends StatelessWidget {
  final String title;
  final Widget child;

  const _Card({required this.title, required this.child});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: panelDecoration(context, radius: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w700,
              color: AppColors.text1,
            ),
          ),
          const SizedBox(height: 12),
          child,
        ],
      ),
    );
  }
}

class _BackupTable extends StatelessWidget {
  final List<BackupRecord> backups;
  final bool showSource;
  final BackupState busy;
  final ValueChanged<BackupRecord> onDownload;
  final ValueChanged<BackupRecord> onRestore;
  final ValueChanged<BackupRecord> onDelete;

  const _BackupTable({
    required this.backups,
    required this.showSource,
    required this.busy,
    required this.onDownload,
    required this.onRestore,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    return StyledDataTable(
      showCheckboxColumn: false,
      columns: [
        tableColumn('Saved on'),
        tableColumn('Type'),
        tableColumn('Contents'),
        tableColumn('Size'),
        tableColumn('Saved by'),
        if (showSource) tableColumn('Covers'),
        tableColumn('Actions'),
      ],
      rows: [
        for (final b in backups)
          DataRow(
            cells: [
              DataCell(Text(formatDateTime(b.createdAt))),
              DataCell(_TypeChip(b)),
              DataCell(Text(describeContents(b))),
              DataCell(Text(formatBytes(b.totalBytes))),
              DataCell(Text(b.createdByName.isEmpty ? '-' : b.createdByName)),
              if (showSource)
                DataCell(
                  Text(
                    b.isStationBackup ? 'Station ${b.serviceID}' : 'Whole system',
                  ),
                ),
              DataCell(_RowActions(
                backup: b,
                disabled: busy.isBusy,
                onDownload: () => onDownload(b),
                onRestore: () => onRestore(b),
                onDelete: () => onDelete(b),
              )),
            ],
          ),
      ],
    );
  }
}

class _TypeChip extends StatelessWidget {
  final BackupRecord backup;

  const _TypeChip(this.backup);

  @override
  Widget build(BuildContext context) {
    final safety = backup.isSafetyCopy;
    final daily = backup.isAutomatic;

    final (label, message, color, bg) = safety
        ? (
            'Before restore',
            'Saved automatically just before a restore that overwrote '
                'reports. Use it to undo that restore.',
            AppColors.warning,
            AppColors.warningBg,
          )
        : daily
            ? (
                'Daily (auto)',
                'Saved automatically by the daily backup. The newest ones '
                    'are kept and older ones are removed.',
                AppColors.success,
                AppColors.successBg,
              )
            : (
                'Manual',
                'Saved by a person using "Back Up Now".',
                AppColors.active,
                AppColors.activeBg,
              );

    return Tooltip(
      message: message,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(999),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: color,
          ),
        ),
      ),
    );
  }
}

class _RowActions extends StatelessWidget {
  final BackupRecord backup;
  final bool disabled;
  final VoidCallback onDownload;
  final VoidCallback onRestore;
  final VoidCallback onDelete;

  const _RowActions({
    required this.backup,
    required this.disabled,
    required this.onDownload,
    required this.onRestore,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          tooltip: 'Download a copy to this computer',
          icon: const Icon(Icons.download_outlined),
          onPressed: disabled ? null : onDownload,
        ),
        IconButton(
          tooltip: 'Restore from this backup',
          icon: const Icon(Icons.settings_backup_restore),
          onPressed: disabled ? null : onRestore,
        ),
        IconButton(
          tooltip: 'Delete this backup',
          icon: const Icon(Icons.delete_outline, color: AppColors.urgent),
          onPressed: disabled ? null : onDelete,
        ),
      ],
    );
  }
}
