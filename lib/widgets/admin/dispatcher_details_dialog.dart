import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '/models/admin/dispatcher_account_model.dart';
import '/utils/admin/department_style.dart';
import '/widgets/common/app_dialog.dart';
import '/widgets/common/dialog_kit.dart';

Future<void> showDispatcherDetailsDialog(
  BuildContext context, {
  required DispatcherAccount dispatcher,
}) {
  return showAppDialog<void>(
    context: context,
    builder: (_) => DispatcherDetailsDialog(dispatcher: dispatcher),
  );
}

/// A dispatcher's full profile, opened by clicking a row in the Dispatcher
/// Accounts table. The table itself only keeps the columns needed to scan
/// the list; Email, Contact Number and Created live here.
class DispatcherDetailsDialog extends StatelessWidget {
  final DispatcherAccount dispatcher;

  const DispatcherDetailsDialog({super.key, required this.dispatcher});

  static final _created = DateFormat('MMM d, y');

  String _orDash(String value) => value.trim().isEmpty ? '—' : value;

  @override
  Widget build(BuildContext context) {
    final createdAt = dispatcher.createdAt;

    return AppDialogShell(
      title: dispatcher.fullName.isEmpty ? 'Dispatcher' : dispatcher.fullName,
      subtitle: 'Dispatcher account',
      icon: Icons.support_agent_outlined,
      size: AppDialogSize.wide,
      badges: [
        DialogStatusBadge(
          label: dispatcher.department.label,
          tone: DialogTone.info,
        ),
      ],
      actions: [
        DialogButton.quiet(
          label: 'Close',
          onPressed: () => Navigator.of(context).pop(),
        ),
      ],
      child: DialogSections(
        children: [
          DialogSection(
            title: 'Profile',
            icon: Icons.person_outline,
            child: DialogFieldGrid(
              minColumnWidth: 220,
              children: [
                DialogField(
                  label: 'Employee ID',
                  value: _orDash(dispatcher.employeeId),
                  emphasize: true,
                ),
                DialogField(
                  label: 'Full Name',
                  value: _orDash(dispatcher.fullName),
                ),
                DialogField(label: 'Email', value: _orDash(dispatcher.email)),
                DialogField(
                  label: 'Contact Number',
                  value: _orDash(dispatcher.contactNumber),
                ),
                DialogField(
                  label: 'Department',
                  value: dispatcher.department.label,
                ),
                DialogField(
                  label: 'Agency / Station',
                  value: _orDash(dispatcher.assignedAgencyName),
                ),
                DialogField(
                  label: 'Account Created',
                  value: createdAt == null
                      ? '—'
                      : _created.format(createdAt.toLocal()),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
