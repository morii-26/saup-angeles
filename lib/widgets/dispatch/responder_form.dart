import 'package:flutter/material.dart';
import '/services/clock/app_clock.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:cloud_functions/cloud_functions.dart';

import '/models/responder_model.dart';
import '/enum/responder_role.dart';
import '/providers/auth_provider.dart';
import '/providers/dispatch_provider.dart';
import '/providers/dispatch_form_providers.dart';
import 'responder_credentials_dialog.dart';
import '/utils/admin/password_generator.dart';
import '/utils/app_colors.dart';
import '/utils/input_formatters.dart';
import '/utils/snackbar_helper.dart';
import '/utils/validators.dart';
import '/widgets/common/dialog_kit.dart';

class ResponderForm extends ConsumerStatefulWidget {
  final ResponderModel? responder;

  /// Shown at the top of the dialog body (the Primary / Partner switch for
  /// police dispatchers).
  final Widget? modeSelector;

  const ResponderForm({super.key, this.responder, this.modeSelector});

  @override
  ConsumerState<ResponderForm> createState() => _ResponderFormState();
}

class _ResponderFormState extends ConsumerState<ResponderForm> {
  //--------------------------------------------------------------------------
  // FORM KEY
  //--------------------------------------------------------------------------

  final _formKey = GlobalKey<FormState>();
  bool _submitAttempted = false;

  //--------------------------------------------------------------------------
  // CONTROLLERS
  //--------------------------------------------------------------------------

  final _nameController = TextEditingController();
  final _emailController = TextEditingController();
  final _contactController = TextEditingController();
  final _passwordController = TextEditingController();
  bool _showPassword = false;

  //--------------------------------------------------------------------------
  // ROLE
  //--------------------------------------------------------------------------

  ResponderRole? _selectedRole;

  // Team Leader designation (see ResponderModel.isTeamLeader).
  bool _isTeamLeader = false;

  // "Can Log In" vs "Non-Loginable Account". Chosen when creating, then fixed
  // for the life of the profile (see ResponderModel.canLogin), so an edit just
  // follows the stored value.
  bool _canLogin = true;

  //--------------------------------------------------------------------------
  // SUBMISSION STATE
  //--------------------------------------------------------------------------

  // Local to this form on purpose — not part of DispatchState. That flag
  // already represents "the responder table is loading" (loadResponders());
  // reusing it here would make the table flash into a loading state every
  // time this dialog submits, which is an unrelated part of the UI.
  bool _isSubmitting = false;

  @override
  void initState() {
    super.initState();

    if (widget.responder != null) {
      _nameController.text = widget.responder!.fullName;
      _emailController.text = widget.responder!.email;
      _contactController.text = widget.responder!.contactNumber;
      _selectedRole = widget.responder!.role;
      _isTeamLeader = widget.responder!.isTeamLeader;
      _canLogin = widget.responder!.canLogin;
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    _emailController.dispose();
    _contactController.dispose();
    _passwordController.dispose();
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

  //---------------------------------------------------------------------------
  // CREATE / UPDATE RESPONDER
  //---------------------------------------------------------------------------

  Future<void> _submit() async {
    if (!_submitValidates()) {
      return;
    }

    if (_isSubmitting) {
      // Guards against a double-tap landing between the validate() call
      // above and the button actually disabling on the next frame.
      return;
    }

    setState(() => _isSubmitting = true);

    final notifier = ref.read(dispatchProvider.notifier);

    // Cleaned values: collapsed spaces, lower-case email, canonical phone.
    final cleanName = Validators.clean(_nameController.text);
    // A non-loginable account has no email: nothing is sent anywhere.
    final cleanEmail =
        _canLogin ? _emailController.text.trim().toLowerCase() : '';
    final cleanPhone = PhoneNumber.normalize(_contactController.text)!;

    try {
      if (widget.responder == null) {
        // CREATE

        final responder = ResponderModel(
          id: '',
          responderCode: '',
          fullName: cleanName,
          email: cleanEmail,
          contactNumber: cleanPhone,
          role: _selectedRole!,
          isActive: true,
          createdAt: AppClock.realNow(),
          isTeamLeader: _isTeamLeader,
          canLogin: _canLogin,
        );

        final password = _passwordController.text;

        final credentials = await notifier.addResponder(
          responder,
          // Empty = let the server create one. Never sent for a non-loginable
          // account (there is no sign-in to give a password to).
          temporaryPassword: _canLogin && password.isNotEmpty ? password : null,
        );

        if (!mounted) return;

        // Show the generated sign-in details once, before closing the form.
        // A non-loginable account has none.
        if (credentials != null) {
          await showResponderCredentialsDialog(
            context,
            fullName: responder.fullName,
            credentials: credentials,
          );

          if (!mounted) return;
        }

        Navigator.pop(context);

        SnackbarHelper.showSuccess(
          context,
          _canLogin
              ? 'Responder account created.'
              : 'Non-loginable responder added.',
        );
      } else {
        // UPDATE

        final updatedResponder = widget.responder!.copyWith(
          fullName: cleanName,
          email: cleanEmail,
          contactNumber: cleanPhone,
          role: _selectedRole!,
          isTeamLeader: _isTeamLeader,
        );

        await notifier.updateResponder(updatedResponder);

        if (!mounted) return;

        Navigator.pop(context);

        SnackbarHelper.showSuccess(context, 'Responder details saved.');
      }
    } on FirebaseFunctionsException catch (error) {
      if (!mounted) return;

      String message = error.message ?? 'An unexpected error occurred.';

      switch (error.code) {
        case 'already-exists':
          message = 'An account with this email address already exists.';
          break;

        case 'invalid-argument':
          message = error.message ?? 'The responder information is invalid.';
          break;

        case 'unauthenticated':
          message = 'You must be signed in to create a responder.';
          break;

        case 'permission-denied':
          message = 'You do not have permission to create responders.';
          break;

        case 'failed-precondition':
          message = error.message ?? 'This could not be completed right now.';
          break;

        case 'internal':
          message = 'Something went wrong on our side. Please try again.';
          break;
      }

      SnackbarHelper.showError(context, message);
    } catch (error) {
      if (!mounted) return;

      SnackbarHelper.showError(
        context,
        'Something went wrong. Please try again.',
      );
    } finally {
      // Runs on both the success and error paths. On success the widget is
      // usually already popped/disposed by the time this executes, so the
      // mounted check makes this a no-op there; on error, this is what
      // re-enables the form.
      if (mounted) {
        setState(() => _isSubmitting = false);
      }
    }
  }

  //--------------------------------------------------------------------------
  // SPACING HELPER
  //--------------------------------------------------------------------------

  /// Inserts a uniform gap between each widget, regardless of which fields
  /// are conditionally present. Fixes the old approach's
  /// inconsistent/duplicated SizedBoxes.
  List<Widget> _withSpacing(List<Widget> children, {double gap = 18}) {
    final spaced = <Widget>[];

    for (var i = 0; i < children.length; i++) {
      spaced.add(children[i]);

      if (i != children.length - 1) {
        spaced.add(SizedBox(height: gap));
      }
    }

    return spaced;
  }

  @override
  Widget build(BuildContext context) {
    final availableRoles = ref.watch(availableResponderRolesProvider);
    final agencyName = ref.watch(
      currentDispatcherProvider.select((d) => d?.assignedAgencyName ?? ''),
    );
    final isCreate = widget.responder == null;

    final fields = <Widget>[
      //------------------------------------------------------------------
      // FULL NAME
      //------------------------------------------------------------------
      TextFormField(
        controller: _nameController,
        enabled: !_isSubmitting,
        textCapitalization: TextCapitalization.words,
        inputFormatters: AppInputFormatters.singleLine(),
        decoration: const InputDecoration(
          labelText: 'Full Name',
          hintText: 'Juan Dela Cruz',
          prefixIcon: Icon(Icons.person_outline),
          border: OutlineInputBorder(),
        ),
        validator: Validators.fullName,
      ),

      //------------------------------------------------------------------
      // EMAIL (only an account that can sign in has one)
      //------------------------------------------------------------------
      if (_canLogin)
      TextFormField(
        controller: _emailController,
        enabled: !_isSubmitting,
        keyboardType: TextInputType.emailAddress,
        autocorrect: false,
        enableSuggestions: false,
        inputFormatters: AppInputFormatters.noSpaces(),
        decoration: const InputDecoration(
          labelText: 'Email Address',
          hintText: 'name@gmail.com',
          helperText: 'The sign-in details are sent here. Use a real address '
              'the responder can open.',
          helperMaxLines: 2,
          prefixIcon: Icon(Icons.email_outlined),
          border: OutlineInputBorder(),
        ),
        validator: Validators.contactEmail,
      ),

      //------------------------------------------------------------------
      // CONTACT NUMBER
      //------------------------------------------------------------------
      TextFormField(
        controller: _contactController,
        enabled: !_isSubmitting,
        keyboardType: TextInputType.phone,
        inputFormatters: AppInputFormatters.phone(),
        decoration: const InputDecoration(
          labelText: 'Contact Number',
          hintText: '09XXXXXXXXX',
          prefixIcon: Icon(Icons.phone_outlined),
          border: OutlineInputBorder(),
        ),
        validator: Validators.mobilePhone,
      ),

      //------------------------------------------------------------------
      // ROLE
      //------------------------------------------------------------------
      DropdownButtonFormField<ResponderRole>(
        initialValue: _selectedRole,
        decoration: const InputDecoration(
          labelText: 'Role',
          prefixIcon: Icon(Icons.badge_outlined),
          border: OutlineInputBorder(),
        ),
        items: availableRoles.map((role) {
          return DropdownMenuItem(
            value: role,
            child: Text(role.displayName),
          );
        }).toList(),
        onChanged: _isSubmitting
            ? null
            : (role) {
                setState(() {
                  _selectedRole = role;
                });
              },
        validator: (value) {
          if (value == null) {
            return 'Please select a responder role.';
          }

          return null;
        },
      ),

      //------------------------------------------------------------------
      // TEAM LEADER
      //------------------------------------------------------------------
      Container(
        decoration: BoxDecoration(
          border: Border.all(color: AppColors.border),
          borderRadius: BorderRadius.circular(4),
        ),
        child: SwitchListTile(
          value: _isTeamLeader,
          onChanged: _isSubmitting
              ? null
              : (value) => setState(() => _isTeamLeader = value),
          secondary: const Icon(Icons.military_tech_outlined),
          title: const Text('Team Leader'),
          subtitle: const Text(
            'Can be named the leader of a team. Shown with a Team Leader '
            'badge.',
          ),
        ),
      ),

      //------------------------------------------------------------------
      // FIRST PASSWORD (create only)
      //------------------------------------------------------------------
      if (isCreate && _canLogin)
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: TextFormField(
                controller: _passwordController,
                enabled: !_isSubmitting,
                obscureText: !_showPassword,
                autocorrect: false,
                enableSuggestions: false,
                inputFormatters: [
                  FilteringTextInputFormatter.deny(RegExp(r'\s')),
                ],
                decoration: InputDecoration(
                  labelText: 'First Password',
                  helperText: 'Optional. If you leave this empty, a safe '
                      'password is created for you.',
                  helperMaxLines: 2,
                  prefixIcon: const Icon(Icons.lock_outline),
                  border: const OutlineInputBorder(),
                  suffixIcon: IconButton(
                    tooltip: _showPassword ? 'Hide password' : 'Show password',
                    icon: Icon(
                      _showPassword
                          ? Icons.visibility_off_outlined
                          : Icons.visibility_outlined,
                    ),
                    onPressed: () =>
                        setState(() => _showPassword = !_showPassword),
                  ),
                ),
                validator: (value) {
                  if (value == null || value.isEmpty) return null;

                  return Validators.temporaryPassword(value);
                },
              ),
            ),
            const SizedBox(width: 12),
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: DialogButton.secondary(
                label: 'Create a Password for Me',
                icon: Icons.auto_fix_high_outlined,
                onPressed: _isSubmitting ? null : _generatePassword,
              ),
            ),
          ],
        ),
    ];

    return AppDialogShell(
      title: isCreate
          ? (_canLogin ? 'Create Responder Account' : 'Add Non-Loginable Responder')
          : 'Edit Responder',
      subtitle: isCreate
          ? (_canLogin
              ? 'Enter the responder\'s details. A first password is created '
                  'automatically and emailed to them.'
              : 'Enter the responder\'s details. No sign-in is created and '
                  'nothing is emailed.')
          : 'Update the responder\'s details below.',
      icon: isCreate ? Icons.person_add_alt_1_outlined : Icons.edit_outlined,
      iconColor: AppColors.active,
      size: AppDialogSize.standard,
      closeEnabled: !_isSubmitting,
      actions: [
        DialogButton.quiet(
          label: 'Cancel',
          onPressed: _isSubmitting ? null : () => Navigator.pop(context),
        ),
        DialogButton(
          label: isCreate
              ? (_canLogin ? 'Create Account' : 'Add Responder')
              : 'Save Changes',
          busyLabel: isCreate ? 'Creating…' : 'Saving…',
          icon: Icons.check,
          busy: _isSubmitting,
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
            if (widget.modeSelector != null) ...[
              widget.modeSelector!,
              const SizedBox(height: 20),
            ],
            // Account type: only when creating. A profile cannot change later
            // because the login (or the lack of one) is created with it.
            if (isCreate) ...[
              SizedBox(
                width: double.infinity,
                child: SegmentedButton<bool>(
                  showSelectedIcon: false,
                  segments: const [
                    ButtonSegment(
                      value: true,
                      icon: Icon(Icons.verified_user_outlined),
                      label: Text('Can Log In'),
                    ),
                    ButtonSegment(
                      value: false,
                      icon: Icon(Icons.person_off_outlined),
                      label: Text('Non-Loginable Account'),
                    ),
                  ],
                  selected: {_canLogin},
                  onSelectionChanged: _isSubmitting
                      ? null
                      : (selection) =>
                          setState(() => _canLogin = selection.first),
                ),
              ),
              if (!_canLogin) ...[
                const SizedBox(height: 12),
                const DialogCallout(
                  tone: DialogTone.info,
                  icon: Icons.info_outline,
                  title: 'No sign-in',
                  message: 'This responder cannot sign in or receive an '
                      'email. They can be added to teams and vehicles and are '
                      'sent out with their vehicle crew, but they cannot be '
                      'dispatched on their own.',
                ),
              ],
              const SizedBox(height: 20),
            ],
            if (!isCreate && !_canLogin) ...[
              const DialogCallout(
                tone: DialogTone.info,
                icon: Icons.person_off_outlined,
                title: 'Non-loginable account',
                message: 'This responder has no sign-in, so there is no email '
                    'to edit.',
              ),
              const SizedBox(height: 20),
            ],
            // The agency is not editable here: the server copies it from the
            // signed-in dispatcher when the responder is created.
            if (isCreate) ...[
              DialogCallout(
                tone: agencyName.isEmpty ? DialogTone.warning : DialogTone.info,
                icon: Icons.local_hospital_outlined,
                title: 'Station',
                message: agencyName.isEmpty
                    ? 'No station is assigned to your account yet. Please ask '
                        'a Super Admin to assign one.'
                    : '$agencyName. The responder is added to your station '
                        'automatically.',
              ),
              const SizedBox(height: 22),
            ],
            ..._withSpacing(fields),
          ],
        ),
      ),
    );
  }
}
