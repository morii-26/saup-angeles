import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/models/responder_model.dart';
import '/models/vehicle_model.dart';
import '/providers/dispatch_provider.dart';
import '/providers/team_provider.dart';
import '/providers/vehicle_provider.dart';
import '/utils/app_colors.dart';
import '/utils/snackbar_helper.dart';
import '/widgets/common/app_dialog.dart';
import '/widgets/common/dialog_kit.dart';
import 'team_leader_badge.dart';
import 'vehicle_form_dialog.dart';
import 'vehicle_responder_picker.dart';

/// One vehicle's crew: who is aboard, plus the controls to add or remove
/// crew, edit the vehicle or delete it. Following the live vehicle, so a
/// change from another dispatcher shows without reopening.
class VehicleCrewDialog extends ConsumerStatefulWidget {
  final String vehicleId;

  const VehicleCrewDialog({super.key, required this.vehicleId});

  @override
  ConsumerState<VehicleCrewDialog> createState() => _VehicleCrewDialogState();
}

class _VehicleCrewDialogState extends ConsumerState<VehicleCrewDialog> {
  // Responders ticked in the "Add Responders" picker.
  Set<String> _pickedIds = {};
  String? _error;

  Future<bool> _run(Future<String?> Function() action, {String? success}) async {
    setState(() => _error = null);

    final error = await action();

    if (!mounted) return false;

    if (error != null) {
      setState(() => _error = error);

      return false;
    }

    if (success != null) SnackbarHelper.showSuccess(context, success);

    return true;
  }

  /// Adds the ticked responders one after another (each is its own
  /// transaction, so one refused responder doesn't undo the others). Stops at
  /// the first refusal and leaves the rest ticked.
  Future<void> _addPicked(
    VehicleModel vehicle,
    List<ResponderModel> picked,
  ) async {
    setState(() => _error = null);

    var added = 0;
    String? failure;

    for (final responder in picked) {
      final error = await ref
          .read(vehicleProvider.notifier)
          .assignResponder(responder.id, vehicleId: vehicle.id);

      if (!mounted) return;

      if (error != null) {
        failure = '${responder.fullName}: $error';
        break;
      }

      added++;
      setState(() {
        _pickedIds = {..._pickedIds}..remove(responder.id);
      });
    }

    if (failure != null) {
      setState(() {
        _error = added == 0
            ? failure
            : 'Added $added of ${picked.length}. $failure';
      });

      return;
    }

    SnackbarHelper.showSuccess(
      context,
      added == 1
          ? 'Added ${picked.first.fullName} to ${vehicle.vehicleName}.'
          : 'Added $added responders to ${vehicle.vehicleName}.',
    );
  }

  Future<void> _delete(VehicleModel vehicle) async {
    final confirmed = await showConfirmDialog(
      context,
      title: 'Delete this vehicle?',
      message: '"${vehicle.vehicleName}" will be deleted and its crew will no '
          'longer share a vehicle, so they will be dispatched separately. The '
          'responders themselves are not deleted.',
      confirmLabel: 'Yes, Delete Vehicle',
      cancelLabel: 'No, Keep Vehicle',
      tone: DialogTone.danger,
    );

    if (!confirmed || !mounted) return;

    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);

    final error =
        await ref.read(vehicleProvider.notifier).deleteVehicle(vehicle.id);

    if (!mounted) return;

    if (error != null) {
      setState(() => _error = error);

      return;
    }

    navigator.pop();
    messenger.showSnackBar(
      SnackBar(content: Text('"${vehicle.vehicleName}" was deleted.')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final vehicle = ref.watch(vehiclesByIdProvider)[widget.vehicleId];

    if (vehicle == null) {
      return AppDialogShell(
        title: 'Vehicle',
        icon: Icons.local_shipping_outlined,
        size: AppDialogSize.standard,
        actions: [
          DialogButton.quiet(
            label: 'Close',
            onPressed: () => Navigator.of(context).pop(),
          ),
        ],
        child: const Text('This vehicle no longer exists.'),
      );
    }

    final busy = ref.watch(vehicleProvider.select((s) => s.isBusy));
    final vehiclesById = ref.watch(vehiclesByIdProvider);
    final responders = ref.watch(dispatchProvider.select((s) => s.responders));
    final byId = {for (final r in responders) r.id: r};

    final eligible = ref
        .watch(vehicleEligibleRespondersProvider)
        .where((r) => !vehicle.hasCrewMember(r.id))
        .toList();

    final teamsById = ref.watch(teamsByIdProvider);

    // Ticked responders that are still eligible, in list order.
    final picked = eligible.where((r) => _pickedIds.contains(r.id)).toList();
    final movingOff = picked
        .where((r) => vehiclesById[r.assignedVehicleID] != null)
        .toList();

    final onIncident = vehicle.responderIDs.any((id) => byId[id]?.isOnIncident ?? false);

    return AppDialogShell(
      title: vehicle.vehicleName,
      subtitle: '${vehicle.type.displayName} · ${vehicle.plateNumber}',
      icon: Icons.local_shipping_outlined,
      iconColor: AppColors.active,
      size: AppDialogSize.wide,
      badges: [
        DialogStatusBadge(
          label: '${vehicle.crewCount} crew',
          tone: DialogTone.info,
        ),
        if (onIncident)
          const DialogStatusBadge(
            label: 'On an incident',
            tone: DialogTone.warning,
            icon: Icons.local_fire_department_outlined,
          ),
      ],
      actions: [
        DialogButton.quiet(
          label: 'Close',
          onPressed: () => Navigator.of(context).pop(),
        ),
        DialogButton.secondary(
          label: 'Edit Vehicle',
          icon: Icons.edit_outlined,
          onPressed: busy
              ? null
              : () => showAppDialog<void>(
                    context: context,
                    barrierDismissible: false,
                    builder: (_) => VehicleFormDialog(vehicle: vehicle),
                  ),
        ),
        DialogButton.secondary(
          label: 'Delete Vehicle',
          icon: Icons.delete_outline,
          tone: DialogTone.danger,
          onPressed: busy ? null : () => _delete(vehicle),
        ),
      ],
      child: DialogSections(
        children: [
          DialogSection(
            title: 'Crew',
            icon: Icons.people_outline,
            description: 'Dispatching any crew member sends the whole crew '
                'together. Anyone who is off duty or on another incident is '
                'left behind.',
            child: vehicle.responderIDs.isEmpty
                ? const Padding(
                    padding: EdgeInsets.symmetric(vertical: 12),
                    child: Text(
                      'No crew yet. Add responders below.',
                      style: TextStyle(color: AppColors.text2),
                    ),
                  )
                : Column(
                    children: [
                      for (final id in vehicle.responderIDs)
                        _crewRow(vehicle, id, byId[id], busy),
                    ],
                  ),
          ),
          DialogSection(
            title: 'Add Responders',
            icon: Icons.person_add_alt_1_outlined,
            description: 'Search by name, responder ID or team name, then '
                'tick one or more responders. Searching a team name lists '
                'everyone on that team.',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (eligible.isEmpty)
                  const Text(
                    'Every active responder at your station is already on '
                    'this vehicle.',
                    style: TextStyle(color: AppColors.text2),
                  )
                else ...[
                  VehicleResponderPicker(
                    responders: eligible,
                    teamsById: teamsById,
                    vehiclesById: vehiclesById,
                    selected: _pickedIds,
                    enabled: !busy,
                    onChanged: (ids) => setState(() => _pickedIds = ids),
                  ),
                  const SizedBox(height: 12),
                  Align(
                    alignment: Alignment.centerRight,
                    child: DialogButton(
                      label: picked.isEmpty ? 'Add' : 'Add ${picked.length}',
                      busyLabel: 'Saving…',
                      icon: Icons.add,
                      busy: busy,
                      onPressed: picked.isEmpty
                          ? null
                          : () => _addPicked(vehicle, picked),
                    ),
                  ),
                ],
                if (movingOff.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  DialogCallout(
                    tone: DialogTone.warning,
                    message: '${movingOff.map((r) => r.fullName).join(', ')} '
                        '${movingOff.length == 1 ? 'is' : 'are'} on another '
                        'vehicle. Adding ${movingOff.length == 1 ? 'them' : 'them all'} '
                        'here moves them off that vehicle.',
                  ),
                ],
              ],
            ),
          ),
          if (_error != null)
            DialogCallout(tone: DialogTone.danger, message: _error!),
        ],
      ),
    );
  }

  Widget _crewRow(
    VehicleModel vehicle,
    String memberId,
    ResponderModel? responder,
    bool busy,
  ) {
    final vm = ref.read(vehicleProvider.notifier);

    final status = responder == null
        ? 'This profile could not be found.'
        : !responder.isActive
            ? 'Inactive'
            : responder.isOnIncident
                ? 'On an incident'
                : responder.isOffDuty
                    ? 'Off duty'
                    : 'Available';

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.dashBg,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    Text(
                      responder?.fullName ?? 'Unknown responder',
                      style: const TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w600,
                        color: AppColors.text1,
                      ),
                    ),
                    if (responder != null && responder.isTeamLeader)
                      const TeamLeaderBadge(compact: true),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  responder == null
                      ? status
                      : [
                          responder.responderCode,
                          responder.role.displayName,
                          status,
                        ].where((p) => p.trim().isNotEmpty).join(' · '),
                  style: const TextStyle(fontSize: 12.5, color: AppColors.text2),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: responder?.isOnIncident ?? false
                ? 'On an incident: change after the response ends'
                : 'Remove from vehicle',
            onPressed: busy || (responder?.isOnIncident ?? false)
                ? null
                : () => _run(
                      () => vm.assignResponder(memberId),
                      success: 'Removed from ${vehicle.vehicleName}.',
                    ),
            icon: const Icon(Icons.person_remove_outlined),
          ),
        ],
      ),
    );
  }
}
