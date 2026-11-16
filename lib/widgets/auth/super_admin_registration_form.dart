import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/providers/bootstrap_provider.dart';
import '/utils/app_colors.dart';
import '/utils/input_formatters.dart';
import '/utils/validators.dart';
import '/widgets/common/auth_widgets.dart';
import '/widgets/common/text_field.dart';

/// First-run screen: shown INSTEAD of the sign-in form while no Super Admin
/// exists. The server generates the login code and password and emails them
/// to the address entered here; nothing about them is shown on screen.
class SuperAdminRegistrationForm extends ConsumerStatefulWidget {
  const SuperAdminRegistrationForm({
    super.key,
    required this.requiresSetupKey,
    required this.onFinished,
  });

  /// The server wants its one-time setup key as well.
  final bool requiresSetupKey;

  /// Called when the person leaves this screen for the sign-in form (after
  /// registering, or because someone else already did).
  final VoidCallback onFinished;

  @override
  ConsumerState<SuperAdminRegistrationForm> createState() =>
      _SuperAdminRegistrationFormState();
}

class _SuperAdminRegistrationFormState
    extends ConsumerState<SuperAdminRegistrationForm> {
  final _formKey = GlobalKey<FormState>();
  bool _submitAttempted = false;
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _backupEmail = TextEditingController();
  final _phone = TextEditingController();
  final _setupKey = TextEditingController();

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    _backupEmail.dispose();
    _phone.dispose();
    _setupKey.dispose();
    super.dispose();
  }

  /// Turns on per-field error display on the first submit press, then runs
  /// the whole-form check. Nothing is validated while the user is typing.
  bool _submitValidates() {
    if (!_submitAttempted) setState(() => _submitAttempted = true);

    return _formKey.currentState?.validate() ?? false;
  }

  Future<void> _submit() async {
    if (ref.read(superAdminRegistrationProvider).isSubmitting) return;

    if (!_submitValidates()) return;

    // Cleaned values, shown back in the form and sent to the server.
    final name = Validators.clean(_name.text);
    final email = _email.text.trim().toLowerCase();
    final backupEmail = _backupEmail.text.trim().toLowerCase();
    final phone = PhoneNumber.normalize(_phone.text)!;

    _name.text = name;
    _email.text = email;
    _backupEmail.text = backupEmail;
    _phone.text = phone;

    await ref.read(superAdminRegistrationProvider.notifier).register(
          fullName: name,
          email: email,
          contactNumber: phone,
          backupEmail: backupEmail,
          setupKey: widget.requiresSetupKey ? _setupKey.text.trim() : null,
        );

    // Someone else registered first: leave this screen.
    if (mounted && ref.read(superAdminRegistrationProvider).alreadySetUp) {
      widget.onFinished();
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(superAdminRegistrationProvider);

    if (state.isDone) {
      return _Done(
        email: _email.text.trim(),
        backupEmail: _backupEmail.text.trim(),
        onContinue: widget.onFinished,
      );
    }

    return AutofillGroup(
      child: Form(
        key: _formKey,
        // Errors stay hidden until the first press of the submit button;
        // after that, each field re-checks as it is edited.
        autovalidateMode: _submitAttempted
            ? AutovalidateMode.onUserInteraction
            : AutovalidateMode.disabled,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'Set up Saup Angeles',
              style: TextStyle(
                fontSize: 26,
                fontWeight: FontWeight.w700,
                color: AppColors.text1,
                letterSpacing: -0.4,
                height: 1.2,
              ),
            ),
            const SizedBox(height: 6),
            const Text(
              'No Super Admin exists yet. Register the first one. Your login '
              'code and password are generated for you and sent to your '
              'email. A recovery contact (below) can hand the account to a new '
              'Super Admin if you ever leave.',
              softWrap: true,
              style: TextStyle(fontSize: 13.5, height: 1.45, color: AppColors.text2),
            ),
            const SizedBox(height: 24),
            AppTextField(
              controller: _name,
              label: 'Full name',
              hint: 'Juan Dela Cruz',
              autofocus: true,
              textInputAction: TextInputAction.next,
              prefixIcon: const Icon(Icons.person_outline_rounded,
                  size: 18, color: AppColors.text3),
              inputFormatters: AppInputFormatters.singleLine(),
              validator: Validators.fullName,
            ),
            const SizedBox(height: 16),
            AppTextField(
              controller: _email,
              label: 'Email address',
              hint: 'you@gmail.com',
              keyboardType: TextInputType.emailAddress,
              textInputAction: TextInputAction.next,
              autofillHints: const [AutofillHints.email],
              prefixIcon: const Icon(Icons.mail_outline_rounded,
                  size: 18, color: AppColors.text3),
              autocorrect: false,
              inputFormatters: AppInputFormatters.noSpaces(),
              validator: Validators.contactEmail,
            ),
            const SizedBox(height: 16),
            AppTextField(
              controller: _backupEmail,
              label: 'Recovery contact email',
              hint: 'Someone you trust, not you',
              keyboardType: TextInputType.emailAddress,
              textInputAction: TextInputAction.next,
              prefixIcon: const Icon(Icons.shield_outlined,
                  size: 18, color: AppColors.text3),
              autocorrect: false,
              inputFormatters: AppInputFormatters.noSpaces(),
              validator: (v) {
                final problem = Validators.contactEmail(v);

                if (problem != null) return problem;

                if (v!.trim().toLowerCase() ==
                    _email.text.trim().toLowerCase()) {
                  return 'The recovery email must differ from your own email';
                }

                return null;
              },
            ),
            const SizedBox(height: 6),
            const Text(
              'Choose someone you trust (for example the head of your '
              'organisation). They can NOT sign in and get no password. If '
              'you resign, they can only hand the account to a new Super '
              'Admin, which removes your access.',
              softWrap: true,
              style: TextStyle(fontSize: 12, height: 1.4, color: AppColors.text3),
            ),
            const SizedBox(height: 16),
            AppTextField(
              controller: _phone,
              label: 'Contact number',
              hint: '09XXXXXXXXX',
              keyboardType: TextInputType.phone,
              textInputAction: widget.requiresSetupKey
                  ? TextInputAction.next
                  : TextInputAction.done,
              prefixIcon: const Icon(Icons.phone_outlined,
                  size: 18, color: AppColors.text3),
              inputFormatters: AppInputFormatters.phone(),
              validator: Validators.mobilePhone,
              onFieldSubmitted: (_) {
                if (!widget.requiresSetupKey) _submit();
              },
            ),
            if (widget.requiresSetupKey) ...[
              const SizedBox(height: 16),
              AppTextField(
                controller: _setupKey,
                label: 'Setup key',
                hint: 'From the person who deployed the system',
                obscureText: true,
                textInputAction: TextInputAction.done,
                prefixIcon: const Icon(Icons.key_outlined,
                    size: 18, color: AppColors.text3),
                autocorrect: false,
                inputFormatters: AppInputFormatters.noSpaces(max: 128),
                validator: (v) => (v ?? '').trim().isEmpty
                    ? 'Enter the setup key'
                    : null,
                onFieldSubmitted: (_) => _submit(),
              ),
            ],
            if (state.errorMessage != null) ...[
              const SizedBox(height: 18),
              _Banner(message: state.errorMessage!),
            ],
            const SizedBox(height: 24),
            PrimaryButton(
              label: 'Register Super Admin',
              isLoading: state.isSubmitting,
              onPressed: _submit,
            ),
          ],
        ),
      ),
    );
  }
}

class _Done extends StatelessWidget {
  const _Done({
    required this.email,
    required this.backupEmail,
    required this.onContinue,
  });

  final String email;
  final String backupEmail;
  final VoidCallback onContinue;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        const Icon(Icons.mark_email_read_outlined,
            size: 40, color: AppColors.brand),
        const SizedBox(height: 16),
        const Text(
          'Check your email',
          style: TextStyle(
            fontSize: 24,
            fontWeight: FontWeight.w700,
            color: AppColors.text1,
            height: 1.2,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          'Your Super Admin account is ready. We sent your 8-character login '
          'code and your password to $email. $backupEmail was told it is '
          'your recovery contact and received no login details.\n\nOn the next screen, type the '
          'login code (not your email) and the password to sign in.',
          softWrap: true,
          style: const TextStyle(
            fontSize: 14,
            height: 1.5,
            color: AppColors.text2,
          ),
        ),
        const SizedBox(height: 24),
        PrimaryButton(
          label: 'Go to Sign In',
          isLoading: false,
          onPressed: onContinue,
        ),
      ],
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
