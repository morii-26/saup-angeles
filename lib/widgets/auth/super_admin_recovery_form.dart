import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/providers/bootstrap_provider.dart';
import '/utils/app_colors.dart';
import '/utils/input_formatters.dart';
import '/utils/validators.dart';
import '/widgets/common/auth_widgets.dart';
import '/widgets/common/text_field.dart';

/// Hands the Super Admin account to a new person when the current one
/// resigns. Used by the RECOVERY CONTACT named at registration, who cannot
/// sign in themselves. Step 1 emails them a code; step 2 takes the code and
/// the new Super Admin's details. The old Super Admin loses access.
class SuperAdminRecoveryForm extends ConsumerStatefulWidget {
  const SuperAdminRecoveryForm({super.key, required this.onBack});

  /// Back to the normal sign-in form.
  final VoidCallback onBack;

  @override
  ConsumerState<SuperAdminRecoveryForm> createState() =>
      _SuperAdminRecoveryFormState();
}

class _SuperAdminRecoveryFormState
    extends ConsumerState<SuperAdminRecoveryForm> {
  final _emailKey = GlobalKey<FormState>();
  final _detailsKey = GlobalKey<FormState>();

  final _backupEmail = TextEditingController();
  final _code = TextEditingController();
  final _name = TextEditingController();
  final _newEmail = TextEditingController();
  final _phone = TextEditingController();
  final _newBackupEmail = TextEditingController();

  @override
  void dispose() {
    _backupEmail.dispose();
    _code.dispose();
    _name.dispose();
    _newEmail.dispose();
    _phone.dispose();
    _newBackupEmail.dispose();
    super.dispose();
  }

  Future<void> _sendCode() async {
    if (!(_emailKey.currentState?.validate() ?? false)) return;

    final email = _backupEmail.text.trim().toLowerCase();

    _backupEmail.text = email;

    await ref.read(successionProvider.notifier).requestCode(email);
  }

  Future<void> _complete() async {
    if (!(_detailsKey.currentState?.validate() ?? false)) return;

    await ref.read(successionProvider.notifier).complete(
          backupEmail: _backupEmail.text.trim().toLowerCase(),
          code: _code.text.trim(),
          fullName: Validators.clean(_name.text),
          email: _newEmail.text.trim().toLowerCase(),
          contactNumber: PhoneNumber.normalize(_phone.text)!,
          newBackupEmail: _newBackupEmail.text.trim().toLowerCase(),
        );
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(successionProvider);

    switch (state.step) {
      case SuccessionStep.enterEmail:
        return _buildEmailStep(state);
      case SuccessionStep.enterCode:
        return _buildDetailsStep(state);
      case SuccessionStep.done:
        return _buildDone();
    }
  }

  // ─── Step 1 ────────────────────────────────────────────────────────────────

  Widget _buildEmailStep(SuccessionState state) {
    return Form(
      key: _emailKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          const _Title('Super Admin recovery'),
          const SizedBox(height: 6),
          const _Body(
            'Only for the recovery contact named when the Super Admin '
            'registered. Enter that email address and we will send a code '
            'to it. You will not be able to sign in as the Super Admin: you '
            'can only hand the account to a new person, which removes the '
            'old Super Admin\'s access.',
          ),
          const SizedBox(height: 24),
          AppTextField(
            controller: _backupEmail,
            label: 'Recovery contact email',
            hint: 'The email that was named as the recovery contact',
            autofocus: true,
            keyboardType: TextInputType.emailAddress,
            textInputAction: TextInputAction.done,
            prefixIcon: const Icon(Icons.shield_outlined,
                size: 18, color: AppColors.text3),
            autocorrect: false,
            inputFormatters: AppInputFormatters.noSpaces(max: 254),
            validator: Validators.email,
            onFieldSubmitted: (_) => _sendCode(),
          ),
          if (state.errorMessage != null) ...[
            const SizedBox(height: 18),
            _Banner(message: state.errorMessage!),
          ],
          const SizedBox(height: 24),
          PrimaryButton(
            label: 'Send code',
            isLoading: state.isSubmitting,
            onPressed: _sendCode,
          ),
          const SizedBox(height: 8),
          TextButton(
            onPressed: widget.onBack,
            child: const Text('Back to sign in'),
          ),
        ],
      ),
    );
  }

  // ─── Step 2 ────────────────────────────────────────────────────────────────

  Widget _buildDetailsStep(SuccessionState state) {
    return Form(
      key: _detailsKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          const _Title('Hand over the account'),
          const SizedBox(height: 6),
          _Body(
            'If ${_backupEmail.text.trim()} is the recovery contact, a '
            '6-digit code was sent to it (valid for 10 minutes). Enter it '
            'with the new Super Admin\'s details. Their login code and '
            'password go to THEM only, and the old Super Admin is locked '
            'out right away.',
          ),
          const SizedBox(height: 24),
          AppTextField(
            controller: _code,
            label: '6-digit code',
            hint: '000000',
            autofocus: true,
            keyboardType: TextInputType.number,
            textInputAction: TextInputAction.next,
            prefixIcon: const Icon(Icons.pin_outlined,
                size: 18, color: AppColors.text3),
            autocorrect: false,
            inputFormatters: [
              FilteringTextInputFormatter.digitsOnly,
              LengthLimitingTextInputFormatter(6),
            ],
            validator: (v) => RegExp(r'^[0-9]{6}$').hasMatch((v ?? '').trim())
                ? null
                : 'Enter the 6-digit code',
          ),
          const SizedBox(height: 16),
          AppTextField(
            controller: _name,
            label: 'New Super Admin: full name',
            hint: 'Juan Dela Cruz',
            textInputAction: TextInputAction.next,
            prefixIcon: const Icon(Icons.person_outline_rounded,
                size: 18, color: AppColors.text3),
            inputFormatters: AppInputFormatters.singleLine(),
            validator: Validators.fullName,
          ),
          const SizedBox(height: 16),
          AppTextField(
            controller: _newEmail,
            label: 'New Super Admin: email',
            hint: 'Their login details are sent here',
            keyboardType: TextInputType.emailAddress,
            textInputAction: TextInputAction.next,
            prefixIcon: const Icon(Icons.mail_outline_rounded,
                size: 18, color: AppColors.text3),
            autocorrect: false,
            inputFormatters: AppInputFormatters.noSpaces(),
            validator: Validators.contactEmail,
          ),
          const SizedBox(height: 16),
          AppTextField(
            controller: _phone,
            label: 'New Super Admin: contact number',
            hint: '09XXXXXXXXX',
            keyboardType: TextInputType.phone,
            textInputAction: TextInputAction.next,
            prefixIcon: const Icon(Icons.phone_outlined,
                size: 18, color: AppColors.text3),
            inputFormatters: AppInputFormatters.phone(),
            validator: Validators.mobilePhone,
          ),
          const SizedBox(height: 16),
          AppTextField(
            controller: _newBackupEmail,
            label: 'New recovery contact email',
            hint: 'Whoever can hand the account over next time',
            keyboardType: TextInputType.emailAddress,
            textInputAction: TextInputAction.done,
            prefixIcon: const Icon(Icons.shield_outlined,
                size: 18, color: AppColors.text3),
            autocorrect: false,
            inputFormatters: AppInputFormatters.noSpaces(),
            validator: (v) {
              final problem = Validators.contactEmail(v);

              if (problem != null) return problem;

              if (v!.trim().toLowerCase() ==
                  _newEmail.text.trim().toLowerCase()) {
                return 'Must differ from the new Super Admin\'s email';
              }

              return null;
            },
            onFieldSubmitted: (_) => _complete(),
          ),
          if (state.errorMessage != null) ...[
            const SizedBox(height: 18),
            _Banner(message: state.errorMessage!),
          ],
          const SizedBox(height: 24),
          PrimaryButton(
            label: 'Hand over Super Admin account',
            isLoading: state.isSubmitting,
            onPressed: _complete,
          ),
          const SizedBox(height: 8),
          TextButton(
            onPressed: widget.onBack,
            child: const Text('Cancel'),
          ),
        ],
      ),
    );
  }

  // ─── Done ──────────────────────────────────────────────────────────────────

  Widget _buildDone() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        const Icon(Icons.verified_user_outlined,
            size: 40, color: AppColors.brand),
        const SizedBox(height: 16),
        const _Title('Account handed over'),
        const SizedBox(height: 8),
        _Body(
          'The new Super Admin was sent their login code and password at '
          '${_newEmail.text.trim()}. The previous Super Admin can no longer '
          'sign in.',
        ),
        const SizedBox(height: 24),
        PrimaryButton(
          label: 'Back to sign in',
          isLoading: false,
          onPressed: widget.onBack,
        ),
      ],
    );
  }
}

class _Title extends StatelessWidget {
  const _Title(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: const TextStyle(
        fontSize: 24,
        fontWeight: FontWeight.w700,
        color: AppColors.text1,
        letterSpacing: -0.4,
        height: 1.2,
      ),
    );
  }
}

class _Body extends StatelessWidget {
  const _Body(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      softWrap: true,
      style: const TextStyle(fontSize: 13.5, height: 1.45, color: AppColors.text2),
    );
  }
}

class _Banner extends StatelessWidget {
  const _Banner({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: AppColors.priorityHighBg,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AppColors.error.withValues(alpha: 0.3)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.error_outline_rounded,
              size: 16, color: AppColors.error),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              softWrap: true,
              style: const TextStyle(
                fontSize: 12.5,
                height: 1.35,
                color: AppColors.error,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
