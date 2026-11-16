import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/enum/vehicle_type.dart';
import '/models/vehicle_model.dart';
import '/providers/auth_provider.dart';
import '/providers/vehicle_provider.dart';
import '/utils/app_colors.dart';
import '/utils/input_formatters.dart';
import '/utils/snackbar_helper.dart';
import '/viewmodels/vehicle_viewmodel.dart';
import '/widgets/common/dialog_kit.dart';

/// Add a vehicle ([vehicle] null) or edit one. The department and station
/// are the dispatcher's own; the type list is limited to their department.
class VehicleFormDialog extends ConsumerStatefulWidget {
  final VehicleModel? vehicle;

  const VehicleFormDialog({super.key, this.vehicle});

  @override
  ConsumerState<VehicleFormDialog> createState() => _VehicleFormDialogState();
}

class _VehicleFormDialogState extends ConsumerState<VehicleFormDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameController;
  late final TextEditingController _plateController;

  VehicleType? _type;
  bool _submitAttempted = false;
  bool _isSubmitting = false;
  String? _error;

  bool get _isCreate => widget.vehicle == null;

  @override
  void initState() {
    super.initState();

    _nameController =
        TextEditingController(text: widget.vehicle?.vehicleName ?? '');
    _plateController =
        TextEditingController(text: widget.vehicle?.plateNumber ?? '');
    _type = widget.vehicle?.type;
  }

  @override
  void dispose() {
    _nameController.dispose();
    _plateController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_submitAttempted) setState(() => _submitAttempted = true);

    if (!(_formKey.currentState?.validate() ?? false)) return;

    if (_isSubmitting) return;

    setState(() {
      _isSubmitting = true;
      _error = null;
    });

    final vm = ref.read(vehicleProvider.notifier);

    final error = _isCreate
        ? await vm.createVehicle(
            plateNumber: _plateController.text,
            vehicleName: _nameController.text,
            type: _type,
          )
        : await vm.updateVehicle(
            widget.vehicle!.id,
            plateNumber: _plateController.text,
            vehicleName: _nameController.text,
            type: _type,
          );

    if (!mounted) return;

    if (error != null) {
      setState(() {
        _isSubmitting = false;
        _error = error;
      });

      return;
    }

    Navigator.of(context).pop();

    SnackbarHelper.showSuccess(
      context,
      _isCreate ? 'Vehicle added.' : 'Vehicle saved.',
    );
  }

  @override
  Widget build(BuildContext context) {
    final department =
        ref.watch(currentDispatcherProvider.select((d) => d?.department));
    final types = department == null
        ? VehicleType.values
        : allowedVehicleTypesFor(department);

    // Editing a vehicle whose stored type is outside the list must still
    // show it, or the dropdown would assert.
    final options = {...types, if (_type != null) _type!}.toList();

    return AppDialogShell(
      title: _isCreate ? 'Add Vehicle' : 'Edit Vehicle',
      subtitle: _isCreate
          ? 'Add the vehicle, then assign responders to its crew.'
          : 'Change the vehicle details.',
      icon: Icons.local_shipping_outlined,
      iconColor: AppColors.active,
      size: AppDialogSize.standard,
      closeEnabled: !_isSubmitting,
      actions: [
        DialogButton.quiet(
          label: 'Cancel',
          onPressed: _isSubmitting ? null : () => Navigator.of(context).pop(),
        ),
        DialogButton(
          label: _isCreate ? 'Add Vehicle' : 'Save',
          busyLabel: 'Saving…',
          icon: Icons.check,
          busy: _isSubmitting,
          onPressed: _submit,
        ),
      ],
      child: Form(
        key: _formKey,
        autovalidateMode: _submitAttempted
            ? AutovalidateMode.onUserInteraction
            : AutovalidateMode.disabled,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextFormField(
              controller: _nameController,
              enabled: !_isSubmitting,
              autofocus: true,
              textCapitalization: TextCapitalization.words,
              inputFormatters: AppInputFormatters.singleLine(),
              decoration: const InputDecoration(
                labelText: 'Vehicle Name',
                hintText: 'Ambulance 1',
                prefixIcon: Icon(Icons.local_shipping_outlined),
                border: OutlineInputBorder(),
              ),
              validator: VehicleViewModel.validateName,
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _plateController,
              enabled: !_isSubmitting,
              textCapitalization: TextCapitalization.characters,
              inputFormatters: AppInputFormatters.singleLine(),
              decoration: const InputDecoration(
                labelText: 'Plate Number',
                hintText: 'ABC 1234',
                prefixIcon: Icon(Icons.pin_outlined),
                border: OutlineInputBorder(),
              ),
              validator: VehicleViewModel.validatePlate,
            ),
            const SizedBox(height: 16),
            DropdownButtonFormField<VehicleType>(
              initialValue: _type,
              decoration: const InputDecoration(
                labelText: 'Type',
                prefixIcon: Icon(Icons.category_outlined),
                border: OutlineInputBorder(),
              ),
              items: [
                for (final type in options)
                  DropdownMenuItem(value: type, child: Text(type.displayName)),
              ],
              onChanged:
                  _isSubmitting ? null : (value) => setState(() => _type = value),
              validator: (value) => value == null ? 'Choose a vehicle type.' : null,
            ),
            if (_error != null) ...[
              const SizedBox(height: 16),
              DialogCallout(tone: DialogTone.danger, message: _error!),
            ],
          ],
        ),
      ),
    );
  }
}
