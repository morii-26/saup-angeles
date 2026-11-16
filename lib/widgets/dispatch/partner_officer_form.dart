import 'package:cloud_functions/cloud_functions.dart';
import '/services/clock/app_clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/enum/responder_role.dart';
import '/models/responder_model.dart';
import '/providers/auth_provider.dart';
import '/providers/dispatch_provider.dart';
import '/utils/app_colors.dart';
import '/utils/input_formatters.dart';
import '/utils/snackbar_helper.dart';
import '/utils/validators.dart';
import '/widgets/common/dialog_kit.dart';

/// Create / edit a partner officer: a NON-LOGIN profile used only to pair
/// with a primary responder when dispatching (police buddy system).
///
/// No email, password or role is asked for: the server creates no Firebase
/// Auth account and nothing is emailed. The station is inherited from the
/// signed-in dispatcher, like for a real responder.
class PartnerOfficerForm extends ConsumerStatefulWidget {
  /// Null = create; otherwise edit this partner.
  final ResponderModel? partner;

  /// Shown at the top of the dialog body (the Primary / Partner switch).
  final Widget? modeSelector;

  const PartnerOfficerForm({super.key, this.partner, this.modeSelector});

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

  bool get _isCreate => widget.partner == null;

  @override
  void initState() {
    super.initState();

    final partner = widget.partner;

    if (partner != null) {
      _nameController.text = partner.fullName;
      _rankController.text = partner.rank;
      _badgeController.text = partner.badgeNumber;
      _contactController.text = partner.contactNumber;
      _unitController.text = partner.unit;
    }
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
      if (_isCreate) {
        // id / createdAt are placeholders: the server assigns both.
        final partner = ResponderModel(
          id: '',
          responderCode: '',
          fullName: cleanName,
          email: '',
          contactNumber: cleanPhone,
          role: ResponderRole.policeOfficer,
          isActive: true,
          createdAt: AppClock.realNow(),
          isPartner: true,
          badgeNumber: cleanBadge,
          rank: cleanRank,
          unit: cleanUnit,
        );

        await notifier.addPartnerOfficer(partner);

        if (!mounted) return;

        Navigator.pop(context);
        SnackbarHelper.showSuccess(context, 'Partner officer added.');
      } else {
        await notifier.updateResponder(
          widget.partner!.copyWith(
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
      }
    } on FirebaseFunctionsException catch (error) {
      if (!mounted) return;

      var message = error.message ?? 'An unexpected error occurred.';

      switch (error.code) {
        case 'already-exists':
          message = error.message ??
              'A partner officer with this badge number already exists.';
          break;
        case 'unauthenticated':
          message = 'You must be signed in to add a partner officer.';
          break;
        case 'permission-denied':
          message = error.message ??
              'You do not have permission to add partner officers.';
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
    final agencyName = ref.watch(
      currentDispatcherProvider.select((d) => d?.assignedAgencyName ?? ''),
    );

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
      title: _isCreate ? 'Add Partner Officer' : 'Edit Partner Officer',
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
          label: _isCreate ? 'Add Partner Officer' : 'Save Changes',
          busyLabel: _isCreate ? 'Adding…' : 'Saving…',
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
            // The agency is not editable: the server copies it from the
            // signed-in dispatcher.
            if (_isCreate) ...[
              DialogCallout(
                tone: agencyName.isEmpty ? DialogTone.warning : DialogTone.info,
                icon: Icons.local_police_outlined,
                title: 'Station',
                message: agencyName.isEmpty
                    ? 'No station is assigned to your account yet. Please ask '
                        'a Super Admin to assign one.'
                    : '$agencyName. The partner officer is added to your '
                        'station automatically.',
              ),
              const SizedBox(height: 22),
            ],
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
