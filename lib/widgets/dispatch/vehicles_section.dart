import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/models/vehicle_model.dart';
import '/providers/dispatch_provider.dart';
import '/providers/vehicle_provider.dart';
import '/utils/app_colors.dart';
import '/widgets/common/app_dialog.dart';
import 'vehicle_crew_dialog.dart';
import 'vehicle_form_dialog.dart';
import '/utils/glass_dashboard_theme.dart';

/// The Vehicles card on the Responders tab: every vehicle of the dispatcher's
/// station with its type, plate and crew, an Add Vehicle button, and a Manage
/// button that opens the crew.
class VehiclesSection extends ConsumerWidget {
  const VehiclesSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(vehicleProvider);
    final responders = ref.watch(dispatchProvider.select((s) => s.responders));
    final onIncidentIds = {
      for (final r in responders)
        if (r.isOnIncident) r.id,
    };

    return Container(
      decoration: panelDecoration(context, radius: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.all(18),
            child: Row(
              children: [
                const Expanded(
                  child: Text(
                    'Vehicles',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                  ),
                ),
                ElevatedButton.icon(
                  onPressed: () => showAppDialog(
                    context: context,
                    barrierDismissible: false,
                    builder: (_) => const VehicleFormDialog(),
                  ),
                  icon: const Icon(Icons.add),
                  label: const Text('Add Vehicle'),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          if (state.loadError != null)
            Padding(
              padding: const EdgeInsets.all(18),
              child: Text(
                state.loadError!,
                style: const TextStyle(color: AppColors.error),
              ),
            )
          else if (state.isLoading && state.vehicles.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 40),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (state.vehicles.isEmpty)
            const _EmptyVehicles()
          else
            for (var i = 0; i < state.vehicles.length; i++) ...[
              if (i > 0) const Divider(height: 1),
              _VehicleRow(
                vehicle: state.vehicles[i],
                onIncident: state.vehicles[i].responderIDs
                    .any(onIncidentIds.contains),
              ),
            ],
        ],
      ),
    );
  }
}

class _EmptyVehicles extends StatelessWidget {
  const _EmptyVehicles();

  @override
  Widget build(BuildContext context) {
    return const Padding(
      padding: EdgeInsets.symmetric(vertical: 40),
      child: Center(
        child: Column(
          children: [
            Icon(Icons.local_shipping_outlined, size: 44, color: AppColors.text3),
            SizedBox(height: 10),
            Text(
              'No vehicles yet',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                color: AppColors.text2,
              ),
            ),
            SizedBox(height: 4),
            Text(
              'Add a vehicle, then assign responders to its crew.',
              style: TextStyle(color: AppColors.text3),
            ),
          ],
        ),
      ),
    );
  }
}

class _VehicleRow extends StatelessWidget {
  final VehicleModel vehicle;
  final bool onIncident;

  const _VehicleRow({required this.vehicle, required this.onIncident});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
      child: Row(
        children: [
          const Icon(Icons.local_shipping_outlined, color: AppColors.slateLight),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  vehicle.vehicleName,
                  style: const TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w600,
                    color: AppColors.text1,
                  ),
                ),
                const SizedBox(height: 4),
                Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 10,
                  runSpacing: 4,
                  children: [
                    Text(
                      '${vehicle.type.displayName} · ${vehicle.plateNumber}',
                      style: const TextStyle(
                        fontSize: 12.5,
                        color: AppColors.text2,
                      ),
                    ),
                    Text(
                      '${vehicle.crewCount} crew',
                      style: const TextStyle(
                        fontSize: 12.5,
                        color: AppColors.text2,
                      ),
                    ),
                    if (onIncident)
                      const Text(
                        'On an incident',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: AppColors.warning,
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
          OutlinedButton.icon(
            onPressed: () => showAppDialog(
              context: context,
              builder: (_) => VehicleCrewDialog(vehicleId: vehicle.id),
            ),
            icon: const Icon(Icons.manage_accounts_outlined, size: 18),
            label: const Text('Manage'),
          ),
        ],
      ),
    );
  }
}
