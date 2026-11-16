import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/enum/emergency_type.dart';
import '/models/admin/dispatcher_account_model.dart';
import '/models/admin/emergency_service_model.dart';
import '/providers/admin/dispatcher_admin_provider.dart';
import '/providers/admin/emergency_service_provider.dart';
import '/utils/app_colors.dart';
import '/utils/admin/department_style.dart';
import '/utils/admin/password_generator.dart';
import '/utils/input_formatters.dart';
import '/utils/validators.dart';
import '/widgets/common/app_dialog.dart';
import '/widgets/common/dialog_kit.dart';

/// Opens the create-dispatcher form. Resolves with the result when an account
/// was created, or null if the dialog was cancelled.
Future<CreateDispatcherResult?> showCreateDispatcherDialog(
  BuildContext context,
) {
  return showAppDialog<CreateDispatcherResult>(
    context: context,
    barrierDismissible: false,
    builder: (_) => const CreateDispatcherDialog(),
  );
}

class CreateDispatcherDialog extends ConsumerStatefulWidget {
  const CreateDispatcherDialog({super.key});

  @override
  ConsumerState<CreateDispatcherDialog> createState() =>
      _CreateDispatcherDialogState();
}

class _CreateDispatcherDialogState
    extends ConsumerState<CreateDispatcherDialog> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _contactController = TextEditingController();

  EmergencyType? _department;
  String? _agencyId;
  bool _showPassword = false;
  bool _submitAttempted = false;

  @override
  void initState() {
    super.initState();
    // A stale error from an earlier attempt must not greet a fresh form.
    Future.microtask(
      () => ref.read(dispatcherAdminProvider.notifier).clearError(),
    );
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
  /// the whole-form check. Nothing is validated while the user is typing.
  bool _submitValidates() {
    if (!_submitAttempted) setState(() => _submitAttempted = true);

    return _formKey.currentState?.validate() ?? false;
  }

  void _generatePassword() {
    setState(() {
      _passwordController.text = PasswordGenerator.generate();
      _showPassword = true;
    });
  }

  Future<void> _submit() async {
    // A second click before the button greys out must not create a second
    // account.
    if (ref.read(dispatcherAdminProvider).isCreating) return;

    if (!_submitValidates()) return;

    // Send the cleaned-up values, and show them back in the form.
    final name = Validators.clean(_nameController.text);
    final email = _emailController.text.trim().toLowerCase();
    final phone = PhoneNumber.normalize(_contactController.text)!;

    _nameController.text = name;
    _emailController.text = email;
    _contactController.text = phone;

    final result = await ref
        .read(dispatcherAdminProvider.notifier)
        .createDispatcher(
          NewDispatcherInput(
            fullName: name,
            email: email,
            temporaryPassword: _passwordController.text,
            contactNumber: phone,
            department: _department!,
            assignedAgencyID: _agencyId!,
          ),
        );

    if (!mounted || result == null) return;

    Navigator.of(context).pop(result);
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(dispatcherAdminProvider);
    final busy = state.isCreating;

    // Agencies the Super Admin can pick: active stations of the chosen
    // department only. The server re-checks this; filtering here is UX.
    final servicesAsync = ref.watch(emergencyServicesProvider);
    final agencies = _department == null
        ? const <EmergencyServiceModel>[]
        : ((servicesAsync.value ?? const <EmergencyServiceModel>[])
            .where((s) => s.type == _department && s.isActive)
            .toList()
          ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase())));
    final agenciesLoading = _department != null && servicesAsync.isLoading;

    return AppDialogShell(
      title: 'Create Dispatcher Account',
      subtitle:
          'The sign-in details are emailed to the dispatcher automatically.',
      icon: Icons.person_add_alt_1_outlined,
      iconColor: AppColors.active,
      size: AppDialogSize.standard,
      closeEnabled: !busy,
      actions: [
        DialogButton.quiet(
          label: 'Cancel',
          onPressed: busy ? null : () => Navigator.of(context).pop(),
        ),
        DialogButton(
          label: 'Create Account & Email Sign-In Details',
          busyLabel: 'Creating Account…',
          icon: Icons.send_outlined,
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
                  title: 'Who Is This Dispatcher?',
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
                          helperText: 'Sign-in details will be sent here. '
                              'Use a real address you can open.',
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
                  description:
                      'The dispatcher uses this to sign in for the first time. '
                      'Press "Create a Password for Me" if you would like the '
                      'system to choose a safe one.',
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
                              tooltip:
                                  _showPassword ? 'Hide password' : 'Show password',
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
                  title: 'Where Will They Work?',
                  description:
                      'Choose the type of service first, then the station.',
                  icon: Icons.business_outlined,
                  child: Column(
                    children: [
                      DropdownButtonFormField<EmergencyType>(
                        initialValue: _department,
                        decoration: const InputDecoration(
                          labelText: 'Department',
                          border: OutlineInputBorder(),
                        ),
                        items: [
                          for (final type in EmergencyType.values)
                            DropdownMenuItem(
                              value: type,
                              child: Row(
                                children: [
                                  Icon(type.icon, size: 18, color: type.color),
                                  const SizedBox(width: 8),
                                  Text(type.label),
                                ],
                              ),
                            ),
                        ],
                        onChanged: busy
                            ? null
                            : (v) => setState(() {
                                  _department = v;
                                  // The old agency belongs to the old
                                  // department.
                                  _agencyId = null;
                                }),
                        validator: (v) =>
                            v == null ? 'Please choose a department' : null,
                      ),
                      const SizedBox(height: 16),
                      // Re-keyed per department so the field starts empty
                      // when the department (and so the agency list) changes.
                      DropdownButtonFormField<String>(
                        key: ValueKey(_department),
                        initialValue: _agencyId,
                        isExpanded: true,
                        decoration: InputDecoration(
                          labelText: 'Station / Agency',
                          border: const OutlineInputBorder(),
                          helperText: _department == null
                              ? 'Choose a department first.'
                              : agenciesLoading
                                  ? 'Loading stations…'
                                  : agencies.isEmpty
                                      ? 'There are no active ${_department!.label} '
                                          'stations yet. Add one under '
                                          'Emergency Services first.'
                                      : null,
                          helperMaxLines: 3,
                        ),
                        items: [
                          for (final agency in agencies)
                            DropdownMenuItem(
                              value: agency.id,
                              child: Text(agency.name, softWrap: true),
                            ),
                        ],
                        onChanged: busy || agencies.isEmpty
                            ? null
                            : (v) => setState(() => _agencyId = v),
                        validator: (v) =>
                            v == null ? 'Please choose a station' : null,
                      ),
                    ],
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
