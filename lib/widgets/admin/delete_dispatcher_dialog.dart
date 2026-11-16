import 'package:flutter/material.dart';

import '/models/admin/dispatcher_account_model.dart';
import '/widgets/common/dialog_kit.dart';

/// Asks the Super Admin to confirm. Resolves to true only on
/// "Yes, Delete Dispatcher".
Future<bool> showDeleteDispatcherDialog(
  BuildContext context,
  DispatcherAccount dispatcher,
) {
  final agency = dispatcher.assignedAgencyName.isEmpty
      ? ''
      : ' from ${dispatcher.assignedAgencyName}';

  return showConfirmDialog(
    context,
    title: 'Delete this dispatcher account?',
    message: 'You are about to remove ${dispatcher.fullName} '
        '(${dispatcher.employeeId})$agency.',
    confirmLabel: 'Yes, Delete Dispatcher',
    cancelLabel: 'No, Keep Account',
    tone: DialogTone.danger,
    extra: const DialogCallout(
      tone: DialogTone.danger,
      title: 'This cannot be undone',
      message: 'Their profile and login will be permanently deleted, and '
          'they will no longer be able to sign in.',
    ),
  );
}

/// Shown when the server refuses because this is the agency's last dispatcher.
Future<void> showCannotDeleteDispatcherDialog(
  BuildContext context,
  String message,
) {
  return showNoticeDialog(
    context,
    title: 'This Dispatcher Cannot Be Deleted',
    message: message,
    tone: DialogTone.danger,
    icon: Icons.block,
  );
}
