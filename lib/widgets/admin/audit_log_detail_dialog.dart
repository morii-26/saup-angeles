import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/models/audit/audit_log_entry.dart';
import '/providers/admin/audit_log_provider.dart';
import '/utils/admin/date_format.dart';
import '/utils/app_colors.dart';
import '/widgets/common/app_dialog.dart';
import '/widgets/common/dialog_kit.dart';

Future<void> showAuditLogDetailDialog(
  BuildContext context,
  AuditLogEntry entry,
) {
  return showAppDialog<void>(
    context: context,
    builder: (_) => AuditLogDetailDialog(entry: entry),
  );
}

/// Shows booleans as Yes / No instead of true / false. Display only: the
/// stored audit entry is never changed.
Object? _yesNo(Object? value) {
  if (value is bool) return value ? 'Yes' : 'No';

  if (value is Map) {
    return value.map((key, v) => MapEntry(key, _yesNo(v)));
  }

  if (value is List) return value.map(_yesNo).toList();

  return value;
}

class AuditLogDetailDialog extends ConsumerWidget {
  final AuditLogEntry entry;

  const AuditLogDetailDialog({super.key, required this.entry});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final names = ref.watch(auditActorNamesProvider);
    final actor = entry.actorName.isNotEmpty
        ? entry.actorName
        : (names[entry.actorId] ?? entry.actorId);

    final metadata = const JsonEncoder.withIndent('  ')
        .convert(_yesNo(entry.metadata));

    return AppDialogShell(
      title: entry.actionLabel,
      subtitle: formatDateTime(entry.createdAt),
      referenceNumber: entry.eventId,
      icon: Icons.history_edu_outlined,
      iconColor: AppColors.active,
      size: AppDialogSize.standard,
      actions: [
        DialogButton(
          label: 'Close',
          onPressed: () => Navigator.of(context).pop(),
        ),
      ],
      child: DialogSections(
        children: [
          DialogSection(
            title: 'Who Did This',
            icon: Icons.person_outline,
            child: DialogFieldGrid(
              children: [
                DialogField(label: 'Name', value: actor, emphasize: true),
                DialogField(label: 'Account Type', value: entry.actorType),
                DialogField(label: 'Account ID', value: entry.actorId),
                DialogField(label: 'Sign-In Method', value: entry.authType),
              ],
            ),
          ),
          DialogSection(
            title: 'What Happened',
            icon: Icons.fact_check_outlined,
            child: DialogFieldGrid(
              children: [
                DialogField(label: 'Date and Time', value: formatDateTime(entry.createdAt)),
                DialogField(label: 'Category', value: entry.category),
                DialogField(label: 'Where It Came From', value: entry.source),
                DialogField(
                  label: 'Item Affected',
                  value: entry.targetId == null
                      ? ''
                      : '${entry.targetType ?? 'Item'}: ${entry.targetId}',
                ),
              ],
            ),
          ),
          DialogSection(
            title: 'More Details',
            description:
                'Technical information. You only need this if you are '
                'asked for it by technical support.',
            icon: Icons.code,
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: AppColors.dashBg,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: AppColors.border),
              ),
              child: SelectableText(
                metadata,
                style: const TextStyle(
                  fontFamily: 'monospace',
                  fontSize: 12.5,
                  height: 1.5,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
