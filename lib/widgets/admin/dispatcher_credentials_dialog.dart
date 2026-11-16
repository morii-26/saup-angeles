import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '/models/admin/dispatcher_account_model.dart';
import '/utils/app_colors.dart';
import '/widgets/common/app_dialog.dart';
import '/widgets/common/dialog_kit.dart';

/// Shows a new dispatcher's sign-in details once, right after the Super Admin
/// creates the account. Mirrors the responder credentials dialog in the
/// Dispatcher dashboard. Not dismissible by tapping outside, so the password
/// can't be lost by an accidental click.
Future<void> showDispatcherCredentialsDialog(
  BuildContext context, {
  required String fullName,
  required String contactEmail,
  required CreateDispatcherResult result,
}) {
  return showAppDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => DispatcherCredentialsDialog(
      fullName: fullName,
      contactEmail: contactEmail,
      result: result,
    ),
  );
}

class DispatcherCredentialsDialog extends StatefulWidget {
  final String fullName;
  final String contactEmail;
  final CreateDispatcherResult result;

  const DispatcherCredentialsDialog({
    super.key,
    required this.fullName,
    required this.contactEmail,
    required this.result,
  });

  @override
  State<DispatcherCredentialsDialog> createState() =>
      _DispatcherCredentialsDialogState();
}

class _DispatcherCredentialsDialogState
    extends State<DispatcherCredentialsDialog> {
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
      title: 'Dispatcher Account Created',
      subtitle: 'Write these details down or copy them now. The password is '
          'shown only this once and cannot be looked up later.',
      icon: Icons.check_circle_outline,
      iconColor: AppColors.success,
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
          DialogCallout(
            tone: r.emailSent ? DialogTone.success : DialogTone.warning,
            icon: r.emailSent
                ? Icons.mark_email_read_outlined
                : Icons.warning_amber_rounded,
            title: r.emailSent ? 'Email sent' : 'Email could not be sent',
            message: r.emailSent
                ? 'These details were also emailed to ${widget.contactEmail}.'
                : 'The email to ${widget.contactEmail} could not be sent. '
                    'Please give these details to ${widget.fullName} '
                    'directly.',
          ),
          const SizedBox(height: 20),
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
                  label: 'Contact Email (details sent here)',
                  value: widget.contactEmail,
                  wide: true,
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          const Text(
            'They sign in with the login code and this password. The system '
            'address above is only used behind the scenes. Please ask them '
            'to keep these details private.',
            style: TextStyle(fontSize: 13, color: AppColors.text2),
          ),
        ],
      ),
    );
  }
}
