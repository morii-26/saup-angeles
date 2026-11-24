import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/models/audit/audit_log_entry.dart';
import '/providers/admin/audit_log_provider.dart';
import '/utils/admin/date_format.dart';
import '/utils/app_colors.dart';
import '/widgets/common/app_dialog.dart';
import '/widgets/common/dialog_kit.dart';
import '/models/audit/audit_constants.dart';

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

const _hiddenMetadataKeys = {'userid', 'uid', 'reporterid'};

/// Drops user-ID keys from the raw metadata shown in the dialog. Display
/// only: the stored audit entry is never changed.
Object? _withoutUserIds(Object? value) {
  if (value is Map) {
    return {
      for (final e in value.entries)
        if (!_hiddenMetadataKeys.contains('${e.key}'.toLowerCase()))
          e.key: _withoutUserIds(e.value),
    };
  }

  if (value is List) return value.map(_withoutUserIds).toList();

  return value;
}

/// Plain-language names for the response fields the server tracks values for.
const _fieldLabels = <String, String>{
  'subLeaderCanUpdate': 'Sub leader can update the case',
  'subLeaderCanViewMedical': 'Sub leader can view medical info',
  'subLeaderID': 'Sub leader',
  'teamID': 'Assigned team',
  'assignedTo': 'Assigned responder (team leader for a team)',
  'status': 'Status',
  'priority': 'Priority',
};

String _fieldLabel(String key) => _fieldLabels[key] ?? key;

/// One before/after value: Yes / No for switches, "None" when empty.
String _valueText(Object? value) {
  if (value == null) return 'None';
  if (value is bool) return value ? 'Yes' : 'No';
  if (value is String && value.isEmpty) return 'None';

  return value.toString();
}

/// `{from, to}` pairs of [AuditLogEntry.changes] as readable lines. A field
/// whose value is not tracked (`{changed: true}`) just says it changed.
List<DialogField> _changeFields(Map<String, dynamic> changes) {
  final fields = <DialogField>[];

  for (final key in changes.keys) {
    final change = changes[key];

    if (change is Map && (change.containsKey('from') || change.containsKey('to'))) {
      fields.add(
        DialogField(
          label: _fieldLabel(key),
          value: '${_valueText(change['from'])}  →  ${_valueText(change['to'])}',
          emphasize: key.startsWith('subLeaderCan'),
        ),
      );
    } else {
      fields.add(DialogField(label: _fieldLabel(key), value: 'Changed'));
    }
  }

  return fields;
}

/// Station ID changes: the old and the new Station ID, plus the station.
List<DialogField> _stationIdChangeFields(Map<String, dynamic> metadata) {
  String text(String key) {
    final value = metadata[key];

    return value is String ? value.trim() : '';
  }

  final oldId = text('oldId');
  final newId = text('newId');
  final name = text('name');

  return [
    if (oldId.isNotEmpty || newId.isNotEmpty)
      DialogField(
        label: 'Station ID',
        value: '${oldId.isEmpty ? 'Unknown' : oldId}  →  '
            '${newId.isEmpty ? 'Unknown' : newId}',
        emphasize: true,
      ),
    if (name.isNotEmpty) DialogField(label: 'Station', value: name),
  ];
}

/// Medical-info views: which role the responder had on the case, and for a
/// sub leader whose permission (the team leader) made it possible.
List<DialogField> _medicalViewFields(
  Map<String, dynamic> metadata,
  Map<String, String> names,
) {
  final role = metadata['role'];
  final delegatedBy = metadata['delegatedBy'];
  final teamId = metadata['teamID'];

  return [
    if (role is String)
      DialogField(
        label: 'Role on the Case',
        value: role == 'subLeader' ? 'Sub leader' : 'Team leader',
        emphasize: true,
      ),
    if (delegatedBy is String && delegatedBy.isNotEmpty)
      DialogField(
        label: 'Allowed By (Team Leader)',
        value: names[delegatedBy] ?? delegatedBy,
      ),
    if (teamId is String && teamId.isNotEmpty)
      DialogField(label: 'Team', value: teamId),
  ];
}

class AuditLogDetailDialog extends ConsumerWidget {
  final AuditLogEntry entry;

  const AuditLogDetailDialog({super.key, required this.entry});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final names = ref.watch(auditActorNamesProvider);
    final actor = entry.actorName.isNotEmpty
        ? entry.actorName
        : (names[entry.actorId] ?? 'Unknown account');

    final metadata = const JsonEncoder.withIndent('  ')
        .convert(_yesNo(_withoutUserIds(entry.metadata)));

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
                      : entry.targetType == AuditTargetType.user
                          ? 'User account'
                          : '${entry.targetType ?? 'Item'}: ${entry.targetId}',
                ),
              ],
            ),
          ),
          if (entry.changes.isNotEmpty)
            DialogSection(
              title: 'What Changed',
              description: 'Value before the change, then after.',
              icon: Icons.compare_arrows,
              child: DialogFieldGrid(children: _changeFields(entry.changes)),
            ),
          if (entry.action == 'emergency_service.id_changed' &&
              _stationIdChangeFields(entry.metadata).isNotEmpty)
            DialogSection(
              title: 'Station ID Change',
              description: 'The Station ID before the change, then after.',
              icon: Icons.badge_outlined,
              child: DialogFieldGrid(
                children: _stationIdChangeFields(entry.metadata),
              ),
            ),
          if (entry.action == 'responder.medical_info_viewed' &&
              _medicalViewFields(entry.metadata, names).isNotEmpty)
            DialogSection(
              title: 'Who Could See It',
              icon: Icons.medical_information_outlined,
              child: DialogFieldGrid(
                children: _medicalViewFields(entry.metadata, names),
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
