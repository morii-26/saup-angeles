import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/models/responder_model.dart';
import '/providers/dispatch_provider.dart';
import '/utils/app_colors.dart';
import '/utils/input_formatters.dart';
import '/utils/snackbar_helper.dart';
import '/utils/validators.dart';
import '/widgets/common/dialog_kit.dart';

/// EDIT-ONLY form for an existing (legacy) partner officer: a NON-LOGIN
/// profile used only to pair with a primary responder when dispatching.
///
/// Partner officers can no longer be created: there is no create mode here,
/// no `createPartnerOfficer` call and no entry in the Create Responder dialog.
/// This form exists only so historical partner profiles stay editable.
class PartnerOfficerForm extends ConsumerStatefulWidget {
  /// The existing partner being edited.
  final ResponderModel partner;

  const PartnerOfficerForm({super.key, required this.partner});

  @override
  ConsumerState<PartnerOfficerForm> createState() => _PartnerOfficerFormState();
}

class _PartnerOfficerFormState extends ConsumerState<PartnerOfficerForm> {
  final _formKey = GlobalKey<FormState>();
  bool _submitAttempted = false;

  final _nameController = TextEditingController();
  final _rankController = TextEditingController();
  final _badgeController = TextEditingController();
  final _contactController = TextEditingController();
  final _unitController = TextEditingController();

  // Local on purpose, like ResponderForm: DispatchState.isLoading means "the
  // table is loading".
  bool _isSubmitting = false;

  @override
  void initState() {
    super.initState();

    final partner = widget.partner;

    _nameController.text = partner.fullName;
    _rankController.text = partner.rank;
    _badgeController.text = partner.badgeNumber;
    _contactController.text = partner.contactNumber;
    _unitController.text = partner.unit;
  }

  @override
  void dispose() {
    _nameController.dispose();
    _rankController.dispose();
    _badgeController.dispose();
    _contactController.dispose();
    _unitController.dispose();
    super.dispose();
  }

  /// Turns on per-field error display on the first submit press, then runs
  /// the whole-form check. Nothing is validated while the user is typing.
  bool _submitValidates() {
    if (!_submitAttempted) setState(() => _submitAttempted = true);

    return _formKey.currentState?.validate() ?? false;
  }

  Future<void> _submit() async {
    if (!_submitValidates()) return;
    if (_isSubmitting) return;

    setState(() => _isSubmitting = true);

    final notifier = ref.read(dispatchProvider.notifier);

    // Cleaned values: collapsed spaces, canonical phone.
    final cleanName = Validators.clean(_nameController.text);
    final cleanBadge = _badgeController.text.trim();
    final cleanRank = Validators.clean(_rankController.text);
    final cleanUnit = Validators.clean(_unitController.text);
    final cleanPhone = PhoneNumber.normalize(_contactController.text)!;

    try {
      await notifier.updateResponder(
        widget.partner.copyWith(
          fullName: cleanName,
          contactNumber: cleanPhone,
          badgeNumber: cleanBadge,
          rank: cleanRank,
          unit: cleanUnit,
        ),
      );

      if (!mounted) return;

      Navigator.pop(context);
      SnackbarHelper.showSuccess(context, 'Partner officer updated.');
    } on FirebaseFunctionsException catch (error) {
      if (!mounted) return;

      var message = error.message ?? 'An unexpected error occurred.';

      switch (error.code) {
        case 'unauthenticated':
          message = 'You must be signed in to edit a partner officer.';
          break;
        case 'permission-denied':
          message = error.message ??
              'You do not have permission to edit partner officers.';
          break;
        case 'internal':
          message = 'Something went wrong on our side. Please try again.';
          break;
      }

      SnackbarHelper.showError(context, message);
    } catch (_) {
      if (!mounted) return;

      SnackbarHelper.showError(
        context,
        'Something went wrong. Please try again.',
      );
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final fields = <Widget>[
      TextFormField(
        controller: _nameController,
        enabled: !_isSubmitting,
        textCapitalization: TextCapitalization.words,
        inputFormatters: AppInputFormatters.singleLine(),
        decoration: const InputDecoration(
          labelText: 'Full Name',
          hintText: 'Pedro Santos',
          prefixIcon: Icon(Icons.person_outline),
          border: OutlineInputBorder(),
        ),
        validator: Validators.fullName,
      ),
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            flex: 2,
            child: TextFormField(
              controller: _badgeController,
              enabled: !_isSubmitting,
              inputFormatters: AppInputFormatters.noSpaces(max: 30),
              decoration: const InputDecoration(
                labelText: 'Badge Number',
                prefixIcon: Icon(Icons.badge_outlined),
                border: OutlineInputBorder(),
              ),
              validator: Validators.badgeNumber,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: TextFormField(
              controller: _rankController,
              enabled: !_isSubmitting,
              inputFormatters: AppInputFormatters.singleLine(max: 20),
              decoration: const InputDecoration(
                labelText: 'Rank (Optional)',
                hintText: 'PO2',
                border: OutlineInputBorder(),
              ),
            ),
          ),
        ],
      ),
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
      TextFormField(
        controller: _unitController,
        enabled: !_isSubmitting,
        inputFormatters: AppInputFormatters.singleLine(max: 60),
        decoration: const InputDecoration(
          labelText: 'Unit or Assignment (Optional)',
          hintText: 'Mobile Patrol 3',
          prefixIcon: Icon(Icons.groups_outlined),
          border: OutlineInputBorder(),
        ),
      ),
    ];

    return AppDialogShell(
      title: 'Edit Partner Officer',
      subtitle: 'A partner officer has no login. They can only be paired with '
          'a responder when you assign one to a report.',
      icon: Icons.people_outline,
      iconColor: AppColors.active,
      size: AppDialogSize.standard,
      closeEnabled: !_isSubmitting,
      actions: [
        DialogButton.quiet(
          label: 'Cancel',
          onPressed: _isSubmitting ? null : () => Navigator.pop(context),
        ),
        DialogButton(
          label: 'Save Changes',
          busyLabel: 'Saving…',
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
            for (var i = 0; i < fields.length; i++) ...[
              fields[i],
              if (i != fields.length - 1) const SizedBox(height: 18),
            ],
          ],
        ),
      ),
    );
  }
}
