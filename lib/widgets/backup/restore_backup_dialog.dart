import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/models/backup/backup_record.dart';
import '/providers/backup_provider.dart';
import '/state/backup_state.dart';
import '/utils/admin/date_format.dart';
import '/utils/app_colors.dart';
import '/utils/backup_format.dart';
import '/widgets/common/dialog_kit.dart';

/// Restore from one backup, in three steps that cannot be skipped:
///   1. choose what to restore and how;
///   2. "Check What Will Change" (a preview that changes nothing);
///   3. "Restore Now".
/// Changing a choice throws the preview away, so the person always confirms
/// exactly what they were shown.
class RestoreBackupDialog extends ConsumerStatefulWidget {
  final BackupRecord backup;
  final List<BackupPart> allowedParts;

  const RestoreBackupDialog({
    super.key,
    required this.backup,
    required this.allowedParts,
  });

  @override
  ConsumerState<RestoreBackupDialog> createState() =>
      _RestoreBackupDialogState();
}

class _RestoreBackupDialogState extends ConsumerState<RestoreBackupDialog> {
  late final List<BackupPart> _available = [
    for (final p in widget.backup.parts)
      if (widget.allowedParts.contains(p)) p,
  ];
  late final Set<BackupPart> _parts = {..._available};

  RestoreMode _mode = RestoreMode.missing;
  RestoreResult? _preview;
  RestoreResult? _done;
  String? _error;

  void _changed(VoidCallback change) {
    setState(() {
      change();
      _preview = null;
      _error = null;
    });
  }

  Future<void> _run({required bool dryRun}) async {
    setState(() => _error = null);

    final outcome = await ref.read(backupViewModelProvider.notifier).restore(
          widget.backup,
          parts: _parts,
          mode: _mode,
          dryRun: dryRun,
        );

    if (!mounted) return;

    setState(() {
      if (!outcome.ok) {
        _error = outcome.error;
      } else if (dryRun) {
        _preview = outcome.result;
      } else {
        _done = outcome.result;
      }
    });
  }

  /// Documents the restore would actually write for the current choices.
  int _willWrite(RestoreResult preview) {
    var n = 0;

    preview.stats.forEach((collection, s) {
      n += s.missing;
      if (_mode == RestoreMode.overwrite && collection != 'audit_logs') {
        n += s.changed;
      }
    });

    return n;
  }

  @override
  Widget build(BuildContext context) {
    final busy = ref.watch(backupViewModelProvider);
    final previewing = busy.busy == BackupBusy.previewing;
    final restoring = busy.busy == BackupBusy.restoring;
    final done = _done;
    final preview = _preview;

    final List<Widget> actions;

    if (done != null) {
      actions = [
        DialogButton(
          label: 'Close',
          onPressed: () => Navigator.of(context).pop(),
        ),
      ];
    } else {
      actions = [
        DialogButton.secondary(
          label: 'Cancel',
          onPressed: busy.isBusy ? null : () => Navigator.of(context).pop(),
        ),
        if (preview == null)
          DialogButton(
            label: 'Check What Will Change',
            busyLabel: 'Checking...',
            icon: Icons.fact_check_outlined,
            busy: previewing,
            onPressed: busy.isBusy || _parts.isEmpty
                ? null
                : () => _run(dryRun: true),
          )
        else
          DialogButton(
            label: 'Restore Now',
            busyLabel: 'Restoring...',
            icon: Icons.settings_backup_restore,
            busy: restoring,
            tone: _mode == RestoreMode.overwrite
                ? DialogTone.danger
                : DialogTone.neutral,
            onPressed: busy.isBusy || _willWrite(preview) == 0
                ? null
                : () => _run(dryRun: false),
          ),
      ];
    }

    return AppDialogShell(
      title: 'Restore From Backup',
      subtitle: 'Saved ${formatDateTime(widget.backup.createdAt)}'
          '${widget.backup.createdByName.isEmpty ? '' : ' by ${widget.backup.createdByName}'}',
      icon: Icons.settings_backup_restore,
      size: AppDialogSize.wide,
      closeEnabled: !busy.isBusy,
      actions: actions,
      child: done != null
          ? _DoneBody(result: done)
          : DialogSections(
              children: [
                DialogSection(
                  title: 'What to restore',
                  child: Column(
                    children: [
                      for (final part in _available)
                        CheckboxListTile(
                          value: _parts.contains(part),
                          contentPadding: EdgeInsets.zero,
                          controlAffinity: ListTileControlAffinity.leading,
                          title: Text(part.label),
                          subtitle: Text(part.description),
                          onChanged: busy.isBusy
                              ? null
                              : (on) => _changed(() {
                                    on == true
                                        ? _parts.add(part)
                                        : _parts.remove(part);
                                  }),
                        ),
                    ],
                  ),
                ),
                DialogSection(
                  title: 'How to restore',
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SegmentedButton<RestoreMode>(
                        showSelectedIcon: false,
                        segments: const [
                          ButtonSegment(
                            value: RestoreMode.missing,
                            label: Text('Bring back deleted only'),
                          ),
                          ButtonSegment(
                            value: RestoreMode.overwrite,
                            label: Text('Also undo changes'),
                          ),
                        ],
                        selected: {_mode},
                        onSelectionChanged: busy.isBusy
                            ? null
                            : (s) => _changed(() => _mode = s.first),
                      ),
                      const SizedBox(height: 12),
                      if (_mode == RestoreMode.missing)
                        const Text(
                          'Safest choice. Only records that were deleted '
                          'since this backup are brought back. Anything '
                          'that still exists is left exactly as it is now.',
                          style: TextStyle(
                            fontSize: 13,
                            color: AppColors.text2,
                            height: 1.5,
                          ),
                        )
                      else
                        const DialogCallout(
                          tone: DialogTone.warning,
                          title: 'Newer work can be replaced',
                          message: 'Reports that were changed after this '
                              'backup go back to how they were then, '
                              'including their status and dispatch. A '
                              'safety copy of your current reports is saved '
                              'first, so you can undo this.',
                        ),
                      if (_parts.contains(BackupPart.audits)) ...[
                        const SizedBox(height: 12),
                        const Text(
                          'Audit logs are never overwritten, whichever '
                          'choice you make. Only entries that are missing '
                          'are put back.',
                          style: TextStyle(
                            fontSize: 13,
                            color: AppColors.text2,
                            height: 1.5,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                if (_error != null)
                  DialogCallout(tone: DialogTone.danger, message: _error!),
                if (preview != null)
                  DialogSection(
                    title: 'What will change',
                    description: 'Nothing has been changed yet.',
                    child: _PreviewBody(
                      result: preview,
                      mode: _mode,
                      willWrite: _willWrite(preview),
                    ),
                  ),
              ],
            ),
    );
  }
}

const _collectionLabels = {
  'reports': 'Reports',
  'responses': 'Responses',
  'media': 'Photos, videos & files',
  'audit_logs': 'Audit logs',
};

List<MapEntry<String, CollectionRestoreStats>> _ordered(RestoreResult r) => [
      for (final key in _collectionLabels.keys)
        if (r.stats[key] != null) MapEntry(key, r.stats[key]!),
    ];

class _PreviewBody extends StatelessWidget {
  final RestoreResult result;
  final RestoreMode mode;
  final int willWrite;

  const _PreviewBody({
    required this.result,
    required this.mode,
    required this.willWrite,
  });

  @override
  Widget build(BuildContext context) {
    const head = TextStyle(
      fontSize: 11,
      fontWeight: FontWeight.w700,
      color: AppColors.slateLight,
    );

    Widget cell(String text, {TextStyle? style}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
          child: Text(text, style: style ?? const TextStyle(fontSize: 13)),
        );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (willWrite == 0)
          const DialogCallout(
            tone: DialogTone.success,
            message: 'Nothing needs to be restored. Everything you chose is '
                'already in place.',
          )
        else
          DialogCallout(
            tone: mode == RestoreMode.overwrite
                ? DialogTone.warning
                : DialogTone.info,
            message: '${formatCount(willWrite)} '
                '${willWrite == 1 ? 'record' : 'records'} will be written.',
          ),
        const SizedBox(height: 12),
        Table(
          columnWidths: const {0: FlexColumnWidth(1.4)},
          border: const TableBorder(
            horizontalInside: BorderSide(color: AppColors.border),
          ),
          children: [
            TableRow(
              children: [
                cell('', style: head),
                cell('IN THIS BACKUP', style: head),
                cell('WILL BE BROUGHT BACK', style: head),
                cell('DIFFERENT NOW', style: head),
                cell('ALREADY THE SAME', style: head),
                cell('LEFT OUT', style: head),
              ],
            ),
            for (final e in _ordered(result))
              TableRow(
                children: [
                  cell(_collectionLabels[e.key]!),
                  cell(formatCount(e.value.total)),
                  cell(formatCount(e.value.missing)),
                  cell(formatCount(e.value.changed)),
                  cell(formatCount(e.value.unchanged)),
                  cell(formatCount(e.value.skipped + e.value.orphaned)),
                ],
              ),
          ],
        ),
        const SizedBox(height: 10),
        Text(
          mode == RestoreMode.overwrite
              ? '"Different now" reports and files will be put back as in the '
                  'backup. Audit logs that differ are kept as they are.'
              : '"Different now" records are kept as they are.',
          style: const TextStyle(fontSize: 12, color: AppColors.text2),
        ),
        const Text(
          '"Left out" is data that belongs to another station, a '
          'response whose report no longer exists, or a photo or video the '
          'backup could not keep (it was already gone, too large, or an '
          'outside link). Missing files are put back at their original '
          'address, so the links in your reports work again.',
          style: TextStyle(fontSize: 12, color: AppColors.text2),
        ),
      ],
    );
  }
}

class _DoneBody extends StatelessWidget {
  final RestoreResult result;

  const _DoneBody({required this.result});

  @override
  Widget build(BuildContext context) {
    final failed = result.failed;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        DialogCallout(
          tone: failed == 0 ? DialogTone.success : DialogTone.warning,
          title: failed == 0 ? 'Restore complete' : 'Restore finished with problems',
          message: failed == 0
              ? 'Your records have been restored.'
              : '${formatCount(failed)} records could not be restored. '
                  'Try the restore again; records already restored are '
                  'skipped.',
        ),
        const SizedBox(height: 12),
        for (final e in _ordered(result))
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: Text(
              '${_collectionLabels[e.key]}: '
              '${formatCount(e.value.written)} restored, '
              '${formatCount(e.value.unchanged)} already in place',
              style: const TextStyle(fontSize: 13),
            ),
          ),
        if (result.safetyBackupId != null) ...[
          const SizedBox(height: 12),
          const DialogCallout(
            tone: DialogTone.info,
            message: 'A safety copy of your reports from just before this '
                'restore was saved. It is in the list as "Before restore" if '
                'you need to undo.',
          ),
        ],
      ],
    );
  }
}
