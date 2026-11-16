import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/providers/admin/super_admin_security_provider.dart';
import '/providers/auth_provider.dart';
import '/providers/session_provider.dart';
import '/utils/app_colors.dart';
import '/widgets/common/auth_widgets.dart';
import '/widgets/common/text_field.dart';

/// Current password + new password. Used by the forced change at the first
/// sign-in, the Security section of the Super Admin profile page, and the
/// dispatcher's Change Password dialog. On success the
/// server signs every device out, so the person signs in again with the new
/// password.
class ChangePasswordForm extends ConsumerStatefulWidget {
  const ChangePasswordForm({
    super.key,
    this.onDone,
    this.onCancel,
    this.actionsProvider,
    this.minLength = 12,
  });

  /// Shortest new password. 12 for the Super Admin, 8 for dispatchers (the
  /// server enforces the same numbers).
  final int minLength;

  /// Which account type's password flow to run. Defaults to the Super
  /// Admin's; the dispatcher profile passes [dispatcherSecurityActionsProvider].
  final Provider<SuperAdminSecurityActions>? actionsProvider;

  /// Called after the password was changed, before signing out.
  final VoidCallback? onDone;

  /// Shows a Cancel button when given (the dialog); the forced change has
  /// none.
  final VoidCallback? onCancel;

  /// Same rules as the server: [minLength]+ characters, upper, lower and a
  /// digit.
  static String? validateNew(String? value, {int minLength = 12}) {
    final v = value ?? '';

    if (v.length < minLength) return 'At least $minLength characters';
    if (v.length > 128) return 'Too long';
    if (RegExp(r'\s').hasMatch(v)) return 'No spaces';

    if (!RegExp(r'[A-Z]').hasMatch(v) ||
        !RegExp(r'[a-z]').hasMatch(v) ||
        !RegExp(r'[0-9]').hasMatch(v)) {
      return 'Use an uppercase letter, a lowercase letter and a number';
    }

    return null;
  }

  @override
  ConsumerState<ChangePasswordForm> createState() => _ChangePasswordFormState();
}

class _ChangePasswordFormState extends ConsumerState<ChangePasswordForm> {
  final _formKey = GlobalKey<FormState>();
  final _current = TextEditingController();
  final _new = TextEditingController();
  final _confirm = TextEditingController();

  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _current.dispose();
    _new.dispose();
    _confirm.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy || !(_formKey.currentState?.validate() ?? false)) return;

    setState(() {
      _busy = true;
      _error = null;
    });

    try {
      await ref
          .read(widget.actionsProvider ?? superAdminSecurityActionsProvider)
          .changePassword(
            currentPassword: _current.text,
            newPassword: _new.text,
          );
    } on SecurityActionException catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = e.message;
        });
      }

      return;
    }

    widget.onDone?.call();

    // The server ended every session, this one included.
    await ref.read(authProvider.notifier).signOut();

    ref
        .read(sessionNoticeProvider.notifier)
        .show('Password changed. Sign in with your new password.');
  }

  Widget _field({
    required TextEditingController controller,
    required String label,
    required String hint,
    required String? Function(String?) validator,
    bool autofocus = false,
    TextInputAction action = TextInputAction.next,
    VoidCallback? onSubmit,
  }) {
    return AppTextField(
      controller: controller,
      label: label,
      hint: hint,
      obscureText: true,
      autofocus: autofocus,
      textInputAction: action,
      prefixIcon: const Icon(Icons.lock_outline_rounded,
          size: 18, color: AppColors.text3),
      autocorrect: false,
      inputFormatters: [LengthLimitingTextInputFormatter(128)],
      validator: validator,
      onFieldSubmitted: onSubmit == null ? null : (_) => onSubmit(),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Form(
      key: _formKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          _field(
            controller: _current,
            label: 'Current password',
            hint: 'The password you signed in with',
            autofocus: true,
            validator: (v) =>
                (v ?? '').isEmpty ? 'Enter your current password' : null,
          ),
          const SizedBox(height: 16),
          _field(
            controller: _new,
            label: 'New password',
            hint: 'At least ${widget.minLength} characters',
            validator: (v) {
              final problem = ChangePasswordForm.validateNew(
                v,
                minLength: widget.minLength,
              );

              if (problem != null) return problem;

              return v == _current.text
                  ? 'Choose a password you have not used here'
                  : null;
            },
          ),
          const SizedBox(height: 16),
          _field(
            controller: _confirm,
            label: 'Repeat new password',
            hint: 'Type the new password again',
            action: TextInputAction.done,
            onSubmit: _submit,
            validator: (v) => v == _new.text ? null : 'Passwords do not match',
          ),
          if (_error != null) ...[
            const SizedBox(height: 16),
            Text(
              _error!,
              softWrap: true,
              style: const TextStyle(
                fontSize: 12.5,
                height: 1.35,
                color: AppColors.error,
              ),
            ),
          ],
          const SizedBox(height: 24),
          PrimaryButton(
            label: 'Change password',
            isLoading: _busy,
            onPressed: _submit,
          ),
          if (widget.onCancel != null) ...[
            const SizedBox(height: 8),
            Center(
              child: TextButton(
                onPressed: _busy ? null : widget.onCancel,
                child: const Text('Cancel'),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
