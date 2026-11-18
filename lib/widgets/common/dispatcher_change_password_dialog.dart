import 'package:flutter/material.dart';

import '/providers/admin/super_admin_security_provider.dart';
import '/widgets/admin/change_password_form.dart';
import '/widgets/common/app_dialog.dart';
import '/widgets/common/dialog_kit.dart';

/// The dispatcher's "Change password" dialog, opened from the profile page.
/// Same form and rules as the Super Admin's, run against the dispatcher
/// callable. On success the server signs every device out, this one
/// included, so the person lands on the sign-in page with a notice.
Future<void> showDispatcherChangePasswordDialog(BuildContext context) {
  return showAppDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (dialogContext) => AppDialogShell(
      title: 'Change password',
      subtitle: 'You will be signed out on every device and need to sign in '
          'again with the new password.',
      icon: Icons.lock_reset_rounded,
      size: AppDialogSize.compact,
      onClose: () => Navigator.of(dialogContext).pop(),
      child: ChangePasswordForm(
        actionsProvider: dispatcherSecurityActionsProvider,
        minLength: 8,
        onDone: () => Navigator.of(dialogContext).pop(),
        onCancel: () => Navigator.of(dialogContext).pop(),
      ),
    ),
  );
}
