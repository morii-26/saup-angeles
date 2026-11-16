import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/models/responder_model.dart';
import '/providers/vehicle_provider.dart';
import '/utils/app_colors.dart';
import '/utils/snackbar_helper.dart';
import '/widgets/common/dialog_kit.dart';

/// "Change Vehicle" from the Responder table: put a responder on a vehicle's
/// crew, move them to another vehicle, or take them off any vehicle.
///
/// Whoever shares a vehicle is dispatched together, so the dialog says who
/// the new crew is.
class AssignVehicleDialog extends ConsumerStatefulWidget {
  final ResponderModel responder;

  const AssignVehicleDialog({super.key, required this.responder});

  @override
  ConsumerState<AssignVehicleDialog> createState() =>
      _AssignVehicleDialogState();
}

class _AssignVehicleDialogState extends ConsumerState<AssignVehicleDialog> {
  late String? _selected;

  bool _isSubmitting = false;
  String? _error;

  @override
  void initState() {
    super.initState();

    _selected = widget.responder.assignedVehicleID.isEmpty
        ? null
        : widget.responder.assignedVehicleID;
  }

  Future<void> _save() async {
    if (_isSubmitting) return;

    setState(() {
      _isSubmitting = true;
      _error = null;
    });

    final vehiclesById = ref.read(vehiclesByIdProvider);

    final error = await ref
        .read(vehicleProvider.notifier)
        .assignResponder(widget.responder.id, vehicleId: _selected);

    if (!mounted) return;

    if (error != null) {
      setState(() {
        _isSubmitting = false;
        _error = error;
      });

      return;
    }

    final name = widget.responder.fullName;
    final message = _selected == null
        ? '$name was taken off their vehicle.'
        : '$name now crews ${vehiclesById[_selected]?.vehicleName ?? 'the vehicle'}.';

    Navigator.of(context).pop();

    SnackbarHelper.showSuccess(context, message);
  }

  @override
  Widget build(BuildContext context) {
    final vehicles = ref.watch(vehicleProvider.select((s) => s.vehicles));
    final vehiclesById = ref.watch(vehiclesByIdProvider);
    final responders = ref.watch(vehicleEligibleRespondersProvider);

    final currentId = widget.responder.assignedVehicleID;
    final currentVehicle = vehiclesById[currentId];

    // A stale or deleted vehicle must not be offered as the current value.
    final value = vehicles.any((v) => v.id == _selected) ? _selected : null;
    final unchanged = (value ?? '') == currentId;

    // Who the responder would crew with, so the dispatcher knows who will go
    // out together.
    final target = vehiclesById[value];
    final mates = target == null
        ? const <ResponderModel>[]
        : responders
            .where((r) => target.hasCrewMember(r.id) && r.id != widget.responder.id)
            .toList();

    return AppDialogShell(
      title: 'Change Vehicle',
      subtitle: widget.responder.fullName,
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
          label: 'Save',
          busyLabel: 'Saving…',
          icon: Icons.check,
          busy: _isSubmitting,
          onPressed: unchanged ? null : _save,
        ),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          DialogCallout(
            tone: DialogTone.info,
            icon: Icons.info_outline,
            title: 'Current vehicle',
            message: currentId.isEmpty
                ? 'Not on a vehicle.'
                : '${currentVehicle?.label ?? 'A vehicle that no longer exists'}. '
                    'Choosing another vehicle moves them off this one.',
          ),
          if (widget.responder.isOnIncident) ...[
            const SizedBox(height: 12),
            const DialogCallout(
              tone: DialogTone.warning,
              message: 'This responder is on an incident. Their vehicle can '
                  'be changed after the response ends.',
            ),
          ],
          const SizedBox(height: 18),
          if (vehicles.isEmpty)
            const DialogCallout(
              tone: DialogTone.warning,
              message: 'No vehicles exist yet. Add a vehicle first.',
            )
          else
            InputDecorator(
              decoration: const InputDecoration(
                labelText: 'Vehicle',
                prefixIcon: Icon(Icons.local_shipping_outlined),
                border: OutlineInputBorder(),
              ),
              child: DropdownButtonHideUnderline(
                child: DropdownButton<String?>(
                  value: value,
                  isExpanded: true,
                  isDense: true,
                  items: [
                    const DropdownMenuItem<String?>(
                      value: null,
                      child: Text('No vehicle'),
                    ),
                    for (final vehicle in vehicles)
                      DropdownMenuItem<String?>(
                        value: vehicle.id,
                        child: Text(
                          '${vehicle.label} · ${vehicle.crewCount} crew',
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: _isSubmitting || widget.responder.isOnIncident
                      ? null
                      : (id) => setState(() => _selected = id),
                ),
              ),
            ),
          if (target != null && mates.isNotEmpty) ...[
            const SizedBox(height: 14),
            DialogCallout(
              tone: DialogTone.info,
              icon: Icons.groups_outlined,
              title: 'Dispatched together',
              message: '${widget.responder.fullName} will go out with '
                  '${mates.map((m) => m.fullName).join(', ')}.',
            ),
          ],
          if (_error != null) ...[
            const SizedBox(height: 16),
            DialogCallout(tone: DialogTone.danger, message: _error!),
          ],
        ],
      ),
    );
  }
}
