import 'package:flutter/material.dart';
import '/widgets/common/dialog_kit.dart';

/// The "Are you sure you want to sign out?" dialog used by the Profile tabs.
/// Returns true when the user confirms.
Future<bool> confirmSignOut(BuildContext context) {
  return showConfirmDialog(
    context,
    title: 'Sign out of your account?',
    message: 'You will need to sign in again to continue using the dashboard.',
    confirmLabel: 'Yes, Sign Out',
    cancelLabel: 'No, Stay Signed In',
    tone: DialogTone.danger,
    icon: Icons.logout_rounded,
    barrierDismissible: false,
  );
}
