import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/providers/admin/super_admin_security_provider.dart';
import '/utils/app_colors.dart';
import '/utils/input_formatters.dart';
import '/utils/validators.dart';
import '/widgets/admin/change_password_form.dart';
import '/widgets/common/app_dialog.dart';
import '/widgets/common/auth_widgets.dart';
import '/widgets/common/dialog_kit.dart';
import '/widgets/common/text_field.dart';

/// The "Security" card on the Super Admin profile page: change the password
/// and change the recovery contact. Both ask for the current password again.
///
/// A sub-role account gets only the password: the recovery contact (and the
/// handover it allows) belongs to the primary Super Admin.
class SuperAdminSecuritySection extends ConsumerWidget {
  const SuperAdminSecuritySection({
    super.key,
    required this.ownEmail,
    this.showRecoveryContact = true,
  });

  /// The Super Admin's own email, so the recovery contact cannot be them.
  final String ownEmail;

  /// False for a sub-role account.
  final bool showRecoveryContact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final security = ref.watch(superAdminSecurityProvider).value;
    final backup = security?.backupEmail;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(Icons.shield_outlined, size: 18),
              SizedBox(width: 8),
              Text('Security',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
            ],
          ),
          const SizedBox(height: 12),
          if (showRecoveryContact) ...[
            const Text(
              'Recovery contact',
              style: TextStyle(fontSize: 12, color: AppColors.text3),
            ),
            const SizedBox(height: 2),
            Text(
              backup ?? 'None set',
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 4),
            const Text(
              'Cannot sign in as you. If you resign, they can only hand the '
              'account to a new Super Admin, and you can cancel that while '
              'you are still here.',
              softWrap: true,
              style:
                  TextStyle(fontSize: 12, height: 1.4, color: AppColors.text3),
            ),
            const SizedBox(height: 14),
          ],
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              OutlinedButton.icon(
                icon: const Icon(Icons.lock_reset_rounded, size: 18),
                label: const Text('Change password'),
                onPressed: () => showAppDialog<void>(
                  context: context,
                  builder: (dialogContext) => _DialogFrame(
                    title: 'Change password',
                    child: ChangePasswordForm(
                      onDone: () => Navigator.of(dialogContext).pop(),
                      onCancel: () => Navigator.of(dialogContext).pop(),
                    ),
                  ),
                ),
              ),
              if (showRecoveryContact)
                OutlinedButton.icon(
                  icon: const Icon(Icons.swap_horiz_rounded, size: 18),
                  label: const Text('Change recovery contact'),
                  onPressed: () => showAppDialog<void>(
                    context: context,
                    builder: (_) => _RecoveryContactDialog(ownEmail: ownEmail),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _DialogFrame extends StatelessWidget {
  const _DialogFrame({required this.title, required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return AppDialogShell(
      title: title,
      size: AppDialogSize.compact,
      onClose: () => Navigator.of(context).pop(),
      child: child,
    );
  }
}

class _RecoveryContactDialog extends ConsumerStatefulWidget {
  const _RecoveryContactDialog({required this.ownEmail});

  final String ownEmail;

  @override
  ConsumerState<_RecoveryContactDialog> createState() =>
      _RecoveryContactDialogState();
}

class _RecoveryContactDialogState
    extends ConsumerState<_RecoveryContactDialog> {
  final _formKey = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();

  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy || !(_formKey.currentState?.validate() ?? false)) return;

    setState(() {
      _busy = true;
      _error = null;
    });

    try {
      await ref.read(superAdminSecurityActionsProvider).changeRecoveryContact(
            currentPassword: _password.text,
            newBackupEmail: _email.text.trim().toLowerCase(),
          );

      if (!mounted) return;

      Navigator.of(context).pop();

      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        const SnackBar(
          content: Text('Recovery contact changed. Everyone involved was told.'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    } on SecurityActionException catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = e.message;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return _DialogFrame(
      title: 'Change recovery contact',
      child: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'The old and the new contact and you are all emailed. The new '
              'contact gets no login details.',
              softWrap: true,
              style: TextStyle(fontSize: 13, height: 1.4, color: AppColors.text2),
            ),
            const SizedBox(height: 16),
            AppTextField(
              controller: _email,
              label: 'New recovery contact email',
              hint: 'Someone you trust, not you',
              autofocus: true,
              keyboardType: TextInputType.emailAddress,
              textInputAction: TextInputAction.next,
              prefixIcon: const Icon(Icons.shield_outlined,
                  size: 18, color: AppColors.text3),
              autocorrect: false,
              inputFormatters: AppInputFormatters.noSpaces(),
              validator: (v) {
                final problem = Validators.contactEmail(v);

                if (problem != null) return problem;

                return v!.trim().toLowerCase() ==
                        widget.ownEmail.trim().toLowerCase()
                    ? 'The recovery contact must be someone other than you'
                    : null;
              },
            ),
            const SizedBox(height: 16),
            AppTextField(
              controller: _password,
              label: 'Your current password',
              hint: 'Needed to confirm it is you',
              obscureText: true,
              textInputAction: TextInputAction.done,
              prefixIcon: const Icon(Icons.lock_outline_rounded,
                  size: 18, color: AppColors.text3),
              autocorrect: false,
              validator: (v) =>
                  (v ?? '').isEmpty ? 'Enter your current password' : null,
              onFieldSubmitted: (_) => _submit(),
            ),
            if (_error != null) ...[
              const SizedBox(height: 16),
              Text(_error!,
                  softWrap: true,
                  style: const TextStyle(
                      fontSize: 12.5, height: 1.35, color: AppColors.error)),
            ],
            const SizedBox(height: 24),
            PrimaryButton(
              label: 'Change recovery contact',
              isLoading: _busy,
              onPressed: _submit,
            ),
            const SizedBox(height: 8),
            Center(
              child: TextButton(
                onPressed: _busy ? null : () => Navigator.of(context).pop(),
                child: const Text('Cancel'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
