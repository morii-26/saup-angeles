import 'package:flutter/material.dart';

import '/providers/admin/super_admin_security_provider.dart';
import '/utils/app_colors.dart';
import '/widgets/admin/change_password_form.dart';
import '/widgets/common/app_dialog.dart';

/// The dispatcher's "Change password" dialog, opened from the profile page.
/// Same form and rules as the Super Admin's, run against the dispatcher
/// callable. On success the server signs every device out, this one
/// included, so the person lands on the sign-in page with a notice.
Future<void> showDispatcherChangePasswordDialog(BuildContext context) {
  return showAppDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (dialogContext) => Dialog(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Change password',
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                  color: AppColors.text1,
                ),
              ),
              const SizedBox(height: 6),
              const Text(
                'You will be signed out on every device and need to sign in '
                'again with the new password.',
                softWrap: true,
                style: TextStyle(
                  fontSize: 12.5,
                  height: 1.4,
                  color: AppColors.text3,
                ),
              ),
              const SizedBox(height: 16),
              ChangePasswordForm(
                actionsProvider: dispatcherSecurityActionsProvider,
                minLength: 8,
                onDone: () => Navigator.of(dialogContext).pop(),
                onCancel: () => Navigator.of(dialogContext).pop(),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
