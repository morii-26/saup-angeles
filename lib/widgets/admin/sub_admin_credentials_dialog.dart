import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '/models/admin/admin_privilege.dart';
import '/models/admin/sub_admin_account_model.dart';
import '/utils/app_colors.dart';
import '/widgets/common/app_dialog.dart';
import '/widgets/common/dialog_kit.dart';

/// Shows a sub-role account's sign-in details once, right after the primary
/// Super Admin creates it (or after a resend whose email could not be sent).
/// It also says whether the sign-in email went out. Not dismissible by
/// tapping outside, so the password cannot be lost by an accidental click.
Future<void> showSubAdminCredentialsDialog(
  BuildContext context, {
  required CreateSubAdminResult result,
  String title = 'Sub-Role Account Created',
}) {
  return showAppDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => SubAdminCredentialsDialog(result: result, title: title),
  );
}

class SubAdminCredentialsDialog extends StatefulWidget {
  const SubAdminCredentialsDialog({
    super.key,
    required this.result,
    this.title = 'Sub-Role Account Created',
  });

  final CreateSubAdminResult result;
  final String title;

  @override
  State<SubAdminCredentialsDialog> createState() =>
      _SubAdminCredentialsDialogState();
}

class _SubAdminCredentialsDialogState extends State<SubAdminCredentialsDialog> {
  bool _copied = false;

  Future<void> _copy() async {
    final r = widget.result;

    await Clipboard.setData(
      ClipboardData(
        text: 'Login Code (sign in with this): ${r.loginCode}\n'
            'First password: ${r.temporaryPassword}\n'
            'Sign-in email (system address): ${r.loginEmail}',
      ),
    );

    if (!mounted) return;

    setState(() => _copied = true);
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.result;

    return AppDialogShell(
      title: widget.title,
      subtitle: 'Write these details down or copy them now. The password is '
          'shown only this once and cannot be looked up later.',
      icon: r.emailSent
          ? Icons.mark_email_read_outlined
          : Icons.warning_amber_rounded,
      iconColor: r.emailSent ? AppColors.success : AppColors.warning,
      size: AppDialogSize.standard,
      actions: [
        DialogButton.secondary(
          label: _copied ? 'Copied!' : 'Copy to Clipboard',
          icon: _copied ? Icons.check : Icons.copy,
          onPressed: _copy,
        ),
        DialogButton(
          label: 'Done',
          onPressed: () => Navigator.of(context).pop(),
        ),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Did the sign-in email go out? If not, the primary Super Admin is
          // the only way these details reach the person.
          if (r.emailSent)
            DialogCallout(
              tone: DialogTone.success,
              title: 'Sign-in email sent',
              message: 'The login code, first password and a summary of '
                  'their privileges were emailed to ${r.contactEmail}.',
            )
          else
            DialogCallout(
              tone: DialogTone.warning,
              title: 'The email could not be sent',
              message: 'The account is ready, but ${r.contactEmail} did not '
                  'receive the details. Give them the login code and '
                  'password below yourself, or press "Resend sign-in email" '
                  'on the account later.',
            ),
          const SizedBox(height: 16),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: AppColors.dashBg,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: AppColors.border),
            ),
            child: DialogFieldGrid(
              minColumnWidth: 200,
              children: [
                DialogField(label: 'Name', value: r.fullName, wide: true),
                DialogField(
                  label: 'Login Code (used to sign in)',
                  value: r.loginCode,
                  emphasize: true,
                ),
                DialogField(
                  label: 'First Password',
                  wide: true,
                  valueWidget: SelectableText(
                    r.temporaryPassword,
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                      fontFamily: 'monospace',
                      letterSpacing: 1,
                      color: AppColors.text1,
                    ),
                  ),
                ),
                DialogField(
                  label: 'Sign-In Email (system address)',
                  value: r.loginEmail,
                  wide: true,
                ),
                DialogField(
                  label: 'Contact Email',
                  value: r.contactEmail,
                  wide: true,
                ),
                DialogField(
                  label: 'Privileges Granted (${r.privileges.length})',
                  wide: true,
                  value: [
                    for (final p in AdminPrivilege.values)
                      if (r.privileges.contains(p)) p.label,
                  ].join(', '),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          const Text(
            'They sign in with the login code and this password, and are '
            'asked to choose a new password straight away. Dashboard and '
            'Profile are always available to them. Please ask them to keep '
            'these details private.',
            style: TextStyle(fontSize: 13, color: AppColors.text2),
          ),
        ],
      ),
    );
  }
}
