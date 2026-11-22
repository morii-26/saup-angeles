import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/models/admin/admin_privilege.dart';
import '/models/admin/sub_admin_account_model.dart';
import '/providers/admin/sub_admin_provider.dart';
import '/utils/admin/password_generator.dart';
import '/utils/app_colors.dart';
import '/utils/input_formatters.dart';
import '/utils/validators.dart';
import '/widgets/admin/privilege_picker.dart';
import '/widgets/common/app_dialog.dart';
import '/widgets/common/dialog_kit.dart';

/// Opens the create sub-role account form. Resolves with the result when an
/// account was created, or null if the dialog was cancelled.
Future<CreateSubAdminResult?> showCreateSubAdminDialog(BuildContext context) {
  return showAppDialog<CreateSubAdminResult>(
    context: context,
    barrierDismissible: false,
    builder: (_) => const CreateSubAdminDialog(),
  );
}

class CreateSubAdminDialog extends ConsumerStatefulWidget {
  const CreateSubAdminDialog({super.key});

  @override
  ConsumerState<CreateSubAdminDialog> createState() =>
      _CreateSubAdminDialogState();
}

class _CreateSubAdminDialogState extends ConsumerState<CreateSubAdminDialog> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _contactController = TextEditingController();

  Set<AdminPrivilege> _privileges = {};
  bool _showPassword = false;
  bool _submitAttempted = false;

  @override
  void initState() {
    super.initState();
    // A stale error from an earlier attempt must not greet a fresh form.
    Future.microtask(() => ref.read(subAdminProvider.notifier).clearError());
  }

  @override
  void dispose() {
    _nameController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    _contactController.dispose();
    super.dispose();
  }

  /// Turns on per-field error display on the first submit press, then runs
  /// the whole-form check (the privilege list is checked with it).
  bool _submitValidates() {
    if (!_submitAttempted) setState(() => _submitAttempted = true);

    final fieldsOk = _formKey.currentState?.validate() ?? false;

    return fieldsOk && _privileges.isNotEmpty;
  }

  void _generatePassword() {
    setState(() {
      // Same generator as the dispatcher form, a little longer: this account
      // can see and change more.
      _passwordController.text = PasswordGenerator.generate(length: 16);
      _showPassword = true;
    });
  }

  Future<void> _submit() async {
    // A second click before the button greys out must not create a second
    // account.
    if (ref.read(subAdminProvider).isCreating) return;

    if (!_submitValidates()) return;

    // Send the cleaned-up values, and show them back in the form.
    final name = Validators.clean(_nameController.text);
    final email = _emailController.text.trim().toLowerCase();
    final phone = PhoneNumber.normalize(_contactController.text)!;

    _nameController.text = name;
    _emailController.text = email;
    _contactController.text = phone;

    final result = await ref.read(subAdminProvider.notifier).createSubAdmin(
          NewSubAdminInput(
            fullName: name,
            email: email,
            contactNumber: phone,
            temporaryPassword: _passwordController.text,
            privileges: _privileges,
          ),
        );

    if (!mounted || result == null) return;

    Navigator.of(context).pop(result);
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(subAdminProvider);
    final busy = state.isCreating;

    return AppDialogShell(
      title: 'Create Sub-Role Account',
      subtitle: 'A Super Admin account that can use only the features you '
          'choose below.',
      icon: Icons.admin_panel_settings_outlined,
      iconColor: AppColors.active,
      size: AppDialogSize.wide,
      closeEnabled: !busy,
      actions: [
        DialogButton.quiet(
          label: 'Cancel',
          onPressed: busy ? null : () => Navigator.of(context).pop(),
        ),
        DialogButton(
          label: 'Create Account',
          busyLabel: 'Creating Account…',
          icon: Icons.person_add_alt_1_outlined,
          busy: busy,
          onPressed: _submit,
        ),
      ],
      child: Form(
        key: _formKey,
        // Errors stay hidden until the first press of the submit button;
        // after that, each field re-checks as it is edited.
        autovalidateMode: _submitAttempted
            ? AutovalidateMode.onUserInteraction
            : AutovalidateMode.disabled,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (state.errorMessage != null) ...[
              DialogCallout(
                tone: DialogTone.danger,
                title: 'The account could not be created',
                message: state.errorMessage!,
              ),
              const SizedBox(height: 20),
            ],
            DialogSections(
              children: [
                DialogSection(
                  title: 'Who Is This For?',
                  icon: Icons.person_outline,
                  child: Column(
                    children: [
                      TextFormField(
                        controller: _nameController,
                        enabled: !busy,
                        textCapitalization: TextCapitalization.words,
                        inputFormatters: AppInputFormatters.singleLine(),
                        decoration: const InputDecoration(
                          labelText: 'Full Name',
                          border: OutlineInputBorder(),
                        ),
                        validator: Validators.fullName,
                      ),
                      const SizedBox(height: 16),
                      TextFormField(
                        controller: _emailController,
                        enabled: !busy,
                        keyboardType: TextInputType.emailAddress,
                        autocorrect: false,
                        enableSuggestions: false,
                        inputFormatters: AppInputFormatters.noSpaces(),
                        decoration: const InputDecoration(
                          labelText: 'Email Address',
                          hintText: 'name@gmail.com',
                          helperText: 'Use a real address they can open.',
                          border: OutlineInputBorder(),
                        ),
                        validator: Validators.staffEmail,
                      ),
                      const SizedBox(height: 16),
                      TextFormField(
                        controller: _contactController,
                        enabled: !busy,
                        keyboardType: TextInputType.phone,
                        inputFormatters: AppInputFormatters.phone(),
                        decoration: const InputDecoration(
                          labelText: 'Contact Number',
                          hintText: '09XXXXXXXXX',
                          border: OutlineInputBorder(),
                        ),
                        validator: Validators.mobilePhone,
                      ),
                    ],
                  ),
                ),
                DialogSection(
                  title: 'First Password',
                  description: 'They use this to sign in the first time, and '
                      'are asked to replace it straight away. Press "Create '
                      'a Password for Me" to have the system choose a safe '
                      'one.',
                  icon: Icons.lock_outline,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: TextFormField(
                          controller: _passwordController,
                          enabled: !busy,
                          obscureText: !_showPassword,
                          autocorrect: false,
                          enableSuggestions: false,
                          inputFormatters: [
                            FilteringTextInputFormatter.deny(RegExp(r'\s')),
                          ],
                          decoration: InputDecoration(
                            labelText: 'Temporary Password',
                            border: const OutlineInputBorder(),
                            suffixIcon: IconButton(
                              tooltip: _showPassword
                                  ? 'Hide password'
                                  : 'Show password',
                              icon: Icon(
                                _showPassword
                                    ? Icons.visibility_off_outlined
                                    : Icons.visibility_outlined,
                              ),
                              onPressed: () => setState(
                                () => _showPassword = !_showPassword,
                              ),
                            ),
                          ),
                          validator: Validators.temporaryPassword,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: DialogButton.secondary(
                          label: 'Create a Password for Me',
                          icon: Icons.auto_fix_high_outlined,
                          onPressed: busy ? null : _generatePassword,
                        ),
                      ),
                    ],
                  ),
                ),
                DialogSection(
                  title: 'What Can They Do?',
                  description: 'Tick the features this account may use. '
                      'Everything else stays hidden from them. You can '
                      'change this later.',
                  icon: Icons.tune_outlined,
                  child: PrivilegePicker(
                    selected: _privileges,
                    enabled: !busy,
                    errorText: _submitAttempted && _privileges.isEmpty
                        ? 'Choose at least one privilege.'
                        : null,
                    onChanged: (next) => setState(() => _privileges = next),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
