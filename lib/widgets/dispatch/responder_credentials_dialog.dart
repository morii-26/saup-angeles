import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '/models/responder_credentials.dart';
import '/utils/app_colors.dart';
import '/widgets/common/app_dialog.dart';
import '/widgets/common/dialog_kit.dart';

/// Shows the new responder's sign-in details once, right after creation.
/// Not dismissible by tapping outside, so the password can't be lost by an
/// accidental click.
Future<void> showResponderCredentialsDialog(
  BuildContext context, {
  required String fullName,
  required ResponderCredentials credentials,
}) {
  return showAppDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => ResponderCredentialsDialog(
      fullName: fullName,
      credentials: credentials,
    ),
  );
}

class ResponderCredentialsDialog extends StatefulWidget {
  final String fullName;
  final ResponderCredentials credentials;

  const ResponderCredentialsDialog({
    super.key,
    required this.fullName,
    required this.credentials,
  });

  @override
  State<ResponderCredentialsDialog> createState() =>
      _ResponderCredentialsDialogState();
}

class _ResponderCredentialsDialogState
    extends State<ResponderCredentialsDialog> {
  bool _copied = false;

  Future<void> _copy() async {
    final c = widget.credentials;

    await Clipboard.setData(
      ClipboardData(
        text: 'Responder Code (sign in with this): ${c.responderCode}\n'
            'First password: ${c.temporaryPassword}',
      ),
    );

    if (!mounted) return;

    setState(() => _copied = true);
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.credentials;

    return AppDialogShell(
      title: 'Responder Account Created',
      subtitle: 'Write these details down or copy them now. The password is '
          'shown only this once and cannot be looked up later.',
      icon: Icons.check_circle_outline,
      iconColor: AppColors.success,
      size: AppDialogSize.standard,
      actions: [
        DialogButton.secondary(
          label: _copied ? 'Copied!' : 'Copy These Details',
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
            tone: c.emailSent ? DialogTone.success : DialogTone.warning,
            icon: c.emailSent
                ? Icons.mark_email_read_outlined
                : Icons.warning_amber_rounded,
            title: c.emailSent ? 'Email sent' : 'Email could not be sent',
            message: c.emailSent
                ? 'These details were also emailed to ${c.email}.'
                : 'The email to ${c.email} could not be sent. Please give '
                    'these details to ${widget.fullName} directly.',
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
                  label: 'Responder Code (used to sign in)',
                  value: c.responderCode,
                  emphasize: true,
                ),
                DialogField(
                  label: 'First Password',
                  wide: true,
                  valueWidget: SelectableText(
                    c.temporaryPassword,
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
                  label: 'Contact Email (details sent here)',
                  value: c.email,
                  wide: true,
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          const Text(
            'They sign in with the responder code and this password, not '
            'with their email address. Please ask them to keep both private.',
            style: TextStyle(fontSize: 13, color: AppColors.text2),
          ),
        ],
      ),
    );
  }
}