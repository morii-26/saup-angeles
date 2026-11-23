import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/enum/emergency_type.dart';
import '/models/admin/emergency_service_model.dart';
import '/providers/admin/emergency_service_provider.dart';
import '/utils/app_colors.dart';
import '/utils/admin/department_style.dart';
import '/utils/snackbar_helper.dart';
import '/widgets/admin/department_chip.dart';
import '/widgets/admin/emergency_service_dialog.dart';
import '/widgets/admin/station_discovery_dialog.dart';
import '/widgets/common/styled_data_table.dart';
import '/widgets/common/table_pagination.dart';
import '/widgets/common/dashboard_stat_card.dart';

class EmergencyServicesView extends ConsumerStatefulWidget {
  const EmergencyServicesView({super.key});

  @override
  ConsumerState<EmergencyServicesView> createState() =>
      _EmergencyServicesViewState();
}

class _EmergencyServicesViewState extends ConsumerState<EmergencyServicesView> {
  String _query = '';
  EmergencyType? _type;
  bool? _active; // null = all

  Future<void> _openDialog({EmergencyServiceModel? existing}) async {
    final id = await showEmergencyServiceDialog(context, existing: existing);

    if (!mounted || id == null) return;

    SnackbarHelper.showSuccess(
      context,
      existing == null ? 'Service $id created.' : '$id updated.',
    );
  }

  Future<void> _openDiscovery() => showStationDiscoveryDialog(context);

  Future<void> _toggle(EmergencyServiceModel s, bool value) async {
    final error =
        await ref.read(emergencyServiceProvider.notifier).setActive(s.id, value);

    if (!mounted || error == null) return;

    SnackbarHelper.showError(context, error);
  }

  List<EmergencyServiceModel> _filter(List<EmergencyServiceModel> all) {
    final q = _query.trim().toLowerCase();

    return all.where((s) {
      if (_type != null && s.type != _type) return false;
      if (_active != null && s.isActive != _active) return false;
      if (q.isEmpty) return true;

      return s.name.toLowerCase().contains(q) ||
          s.id.toLowerCase().contains(q) ||
          s.address.toLowerCase().contains(q);
    }).toList();
  }

  /// "—" until the list has loaded, so a 0 is always a real zero.
  Widget _buildKpis(List<EmergencyServiceModel>? list) {
    String count(bool Function(EmergencyServiceModel) test) =>
        list == null ? '—' : '${list.where(test).length}';

    final missing = list?.where((s) => s.location == null).length ?? 0;

    return DashboardStatRow(
      cards: [
        DashboardStatCard(
          icon: Icons.apartment_outlined,
          iconBg: AppColors.rowHover,
          iconColor: AppColors.slateLight,
          value: list == null ? '—' : '${list.length}',
          label: 'Stations',
          note: 'All agencies',
        ),
        DashboardStatCard(
          icon: Icons.check_circle_outline,
          iconBg: AppColors.successBg,
          iconColor: AppColors.success,
          value: count((s) => s.isActive),
          label: 'Active',
          note: 'Receiving reports',
        ),
        DashboardStatCard(
          icon: Icons.pause_circle_outline,
          iconBg: AppColors.warningBg,
          iconColor: AppColors.warning,
          value: count((s) => !s.isActive),
          label: 'Inactive',
        ),
        DashboardStatCard(
          icon: Icons.location_off_outlined,
          iconBg: missing > 0 ? AppColors.urgentBg : AppColors.rowHover,
          iconColor: missing > 0 ? AppColors.urgent : AppColors.slateLight,
          value: count((s) => s.location == null),
          label: 'Missing Location',
          note: 'Cannot be shown on the map',
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final services = ref.watch(emergencyServicesProvider);

    return SingleChildScrollView(
      padding: const EdgeInsets.all(28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildKpis(services.value),
          const SizedBox(height: 20),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: 12,
            children: [
              Wrap(
                spacing: 12,
                runSpacing: 12,
                children: [
              SizedBox(
                width: 300,
                child: TextField(
                  onChanged: (v) => setState(() => _query = v),
                  decoration: const InputDecoration(
                    hintText: 'Search name, ID or address',
                    prefixIcon: Icon(Icons.search),
                    isDense: true,
                    filled: true,
                    fillColor: Colors.white,
                    border: OutlineInputBorder(),
                  ),
                ),
              ),
              SizedBox(
                width: 170,
                child: DropdownButtonFormField<EmergencyType?>(
                  initialValue: _type,
                  isDense: true,
                  decoration: const InputDecoration(
                    filled: true,
                    fillColor: Colors.white,
                    border: OutlineInputBorder(),
                  ),
                  items: [
                    const DropdownMenuItem(value: null, child: Text('All types')),
                    for (final t in EmergencyType.values)
                      DropdownMenuItem(value: t, child: Text(t.label)),
                  ],
                  onChanged: (v) => setState(() => _type = v),
                ),
              ),
              SizedBox(
                width: 150,
                child: DropdownButtonFormField<bool?>(
                  initialValue: _active,
                  isDense: true,
                  decoration: const InputDecoration(
                    filled: true,
                    fillColor: Colors.white,
                    border: OutlineInputBorder(),
                  ),
                  items: const [
                    DropdownMenuItem(value: null, child: Text('Any status')),
                    DropdownMenuItem(value: true, child: Text('Active')),
                    DropdownMenuItem(value: false, child: Text('Inactive')),
                  ],
                  onChanged: (v) => setState(() => _active = v),
                ),
              ),
                ],
              ),
              Wrap(
                spacing: 12,
                runSpacing: 12,
                children: [
                  OutlinedButton.icon(
                    onPressed: _openDiscovery,
                    icon: const Icon(Icons.travel_explore_outlined, size: 18),
                    label: const Text('Discover Stations'),
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(0, 44),
                    ),
                  ),
                  ElevatedButton.icon(
                    onPressed: () => _openDialog(),
                    icon: const Icon(Icons.add_location_alt_outlined, size: 18),
                    label: const Text('Add Service'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.brand,
                      foregroundColor: Colors.white,
                      minimumSize: const Size(0, 44),
                    ),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 20),
          services.when(
            loading: () => const Padding(
              padding: EdgeInsets.all(48),
              child: Center(child: CircularProgressIndicator()),
            ),
            error: (e, _) => Padding(
              padding: const EdgeInsets.all(24),
              child: Text(
                'Could not load emergency services. Check your Firestore '
                'rules.\n$e',
                style: const TextStyle(color: AppColors.error),
              ),
            ),
            data: (all) {
              final rows = _filter(all);

              return Container(
                width: double.infinity,
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppColors.border),
                ),
                child: rows.isEmpty
                    ? const Padding(
                        padding: EdgeInsets.all(32),
                        child: Center(child: Text('No services found.')),
                      )
                    : PaginatedTableView<EmergencyServiceModel>(
                        items: rows,
                        // Back to page 1 when the search or filters change.
                        resetKey: Object.hash(_query, _type, _active),
                        // Contact and Coordinates are in the edit dialog
                        // (click a row).
                        builder: (context, pageItems) => StyledDataTable(
                          showCheckboxColumn: false,
                          columns: [
                            tableColumn('Station ID'),
                            tableColumn('Name'),
                            tableColumn('Type'),
                            tableColumn('Address'),
                            tableColumn('Active'),
                            tableColumn(''),
                          ],
                          rows: [
                            for (final s in pageItems)
                              DataRow(
                                onSelectChanged: (_) =>
                                    _openDialog(existing: s),
                                cells: [
                                  DataCell(Text(s.id)),
                                  DataCell(
                                    Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Text(s.name),
                                        if (s.placeId != null) ...[
                                          const SizedBox(width: 6),
                                          const Tooltip(
                                            message: 'Linked to a Google place',
                                            child: Icon(Icons.link,
                                                size: 14,
                                                color: AppColors.slateMuted),
                                          ),
                                        ],
                                      ],
                                    ),
                                  ),
                                  DataCell(DepartmentChip(type: s.type)),
                                  DataCell(
                                    ConstrainedBox(
                                      constraints:
                                          const BoxConstraints(maxWidth: 240),
                                      child: Text(
                                        s.address,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                  ),
                                  DataCell(
                                    Switch(
                                      materialTapTargetSize:
                                          MaterialTapTargetSize.shrinkWrap,
                                      value: s.isActive,
                                      onChanged: (v) => _toggle(s, v),
                                    ),
                                  ),
                                  DataCell(
                                    IconButton(
                                      tooltip: 'Edit',
                                      icon: const Icon(Icons.edit_outlined),
                                      onPressed: () =>
                                          _openDialog(existing: s),
                                    ),
                                  ),
                                ],
                              ),
                          ],
                        ),
                      ),
              );
            },
          ),
        ],
      ),
    );
  }
}
