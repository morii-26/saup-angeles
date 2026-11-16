import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/utils/app_colors.dart';
import '/providers/dispatch_provider.dart';
import '/providers/team_provider.dart';
import '/providers/vehicle_provider.dart';
import '/models/responder_model.dart';
import '/repositories/dispatch_repository.dart'
    show DeactivationBlock, DeactivationBlockedException;
import 'assign_team_dialog.dart';
import 'assign_vehicle_dialog.dart';
import 'edit_responder_dialog.dart';
import 'team_leader_badge.dart';
import 'responder_details_dialog.dart';
import '/utils/snackbar_helper.dart';
import '/providers/filtered_responders_provider.dart';
import '/widgets/common/app_dialog.dart';
import '/widgets/common/dialog_kit.dart';
import '/widgets/common/table_pagination.dart';
import '/utils/glass_dashboard_theme.dart';

enum ResponderAction {
  viewDetails,
  edit,
  assignTeam,
  assignVehicle,
  activate,
  deactivate,
}

class ResponderTable extends ConsumerWidget {
  const ResponderTable({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(dispatchProvider);

    final responders =
    ref.watch(filteredRespondersProvider);

    return Container(
      decoration: panelDecoration(context, radius: 12),
      child: Column(
        children: [
          const Padding(
            padding: EdgeInsets.all(18),
            child: Row(
              children: [
                Text(
                  'Responders',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),

          const Divider(height: 1),

          responders.isEmpty
              ? const _EmptyState()
              : _ResponderDataTable(
            responders: responders,
            sortColumnIndex: state.sortColumnIndex,
            sortAscending: state.sortAscending,
          )
        ],
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState();

  @override
  Widget build(BuildContext context) {
    return const Padding(
      padding: EdgeInsets.symmetric(vertical: 60),
      child: Column(
        children: [
          Icon(
            Icons.people_outline,
            size: 48,
            color: AppColors.text3,
          ),
          SizedBox(height: 12),
          Text(
            'No responder accounts found',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w600,
              color: AppColors.text2,
            ),
          ),
          SizedBox(height: 6),
          Text(
            'Try changing your search or filters.',
            style: TextStyle(
              color: AppColors.text3,
            ),
          ),
        ],
      ),
    );
  }
}

class _StatusBadge extends StatelessWidget {
    final bool isActive;

    const _StatusBadge({
      required this.isActive,
    });

    @override
    Widget build(BuildContext context) {
      final backgroundColor =
          isActive ? Colors.green.shade100 : Colors.red.shade100;

      final textColor =
          isActive ? Colors.green.shade800 : Colors.red.shade800;

      final icon =
          isActive ? Icons.check_circle : Icons.cancel;

      return Container(
        padding: const EdgeInsets.symmetric(
          horizontal: 10,
          vertical: 6,
        ),
        decoration: BoxDecoration(
          color: backgroundColor,
          borderRadius: BorderRadius.circular(20),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 16,
              color: textColor,
            ),
            const SizedBox(width: 6),
            Text(
              isActive ? 'Active' : 'Inactive',
              style: TextStyle(
                color: textColor,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      );
    }
  }

/// The On Duty / Off Duty switch for one responder. It writes `isOnDuty` only;
/// the dispatch lock (`isAvailable`) is never touched from here.
///
///  * Available   switch on (on duty and free to be dispatched)
///  * Off Duty    switch off (taken out of rotation by a dispatcher)
///  * On Incident switch locked: the dispatch flow owns the lock until the
///                response ends
///  * Inactive    switch locked: activate the account first
///
/// A partner officer is switched the same way (it controls whether they can
/// be paired).
class _AvailabilityCell extends ConsumerWidget {
  final ResponderModel responder;

  const _AvailabilityCell({required this.responder});

  Future<void> _toggle(
    BuildContext context,
    WidgetRef ref,
    bool value,
  ) async {
    final error = await ref
        .read(dispatchProvider.notifier)
        .setDuty(responder, isOnDuty: value);

    if (!context.mounted) return;

    if (error != null) {
      SnackbarHelper.showError(context, error);

      return;
    }

    SnackbarHelper.showSuccess(
      context,
      value
          ? '${responder.fullName} is on duty.'
          : '${responder.fullName} is off duty.',
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final busy = ref.watch(
      dispatchProvider.select((s) => s.availabilityBusy.contains(responder.id)),
    );

    final String label;
    final Color color;
    final String? lockedReason;

    if (!responder.isActive) {
      label = 'Inactive';
      color = Colors.grey.shade600;
      lockedReason = 'Activate this account to change availability.';
    } else if (responder.isOnIncident) {
      label = 'On Incident';
      color = AppColors.active;
      lockedReason = 'On an incident. Available again when the response ends.';
    } else if (responder.isDispatchable) {
      label = 'Available';
      color = Colors.green.shade700;
      lockedReason = null;
    } else {
      label = 'Off Duty';
      color = Colors.orange.shade800;
      lockedReason = null;
    }

    final locked = lockedReason != null;

    return Tooltip(
      message: lockedReason ??
          (responder.isDispatchable
              ? 'Tap to set off duty'
              : 'Tap to set on duty'),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Switch(
            value: responder.isDispatchable,
            // null = disabled: locked, or a write for this row is running.
            onChanged: locked || busy
                ? null
                : (value) => _toggle(context, ref, value),
          ),
          const SizedBox(width: 6),
          SizedBox(
            width: 84,
            child: busy
                ? const Align(
                    alignment: Alignment.centerLeft,
                    child: SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  )
                : Text(
                    label,
                    style: TextStyle(
                      color: color,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

/// The responder's vehicle name and plate, or a dash. Partners have none.
class _VehicleCell extends ConsumerWidget {
  final ResponderModel responder;

  const _VehicleCell({required this.responder});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (responder.isPartner || responder.assignedVehicleID.isEmpty) {
      return const Text('—');
    }

    final vehicle = ref.watch(
      vehiclesByIdProvider.select((v) => v[responder.assignedVehicleID]),
    );

    return Text(vehicle?.label ?? '—');
  }
}

/// The responder's team name, or a dash. Partners have no team.
class _TeamCell extends ConsumerWidget {
  final ResponderModel responder;

  const _TeamCell({required this.responder});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (responder.isPartner || responder.teamID.isEmpty) {
      return const Text('—');
    }

    final team = ref.watch(
      teamsByIdProvider.select((teams) => teams[responder.teamID]),
    );

    return Text(team?.teamName ?? '—');
  }
}

class _TypeBadge extends StatelessWidget {
  final ResponderModel responder;

  const _TypeBadge({required this.responder});

  @override
  Widget build(BuildContext context) {
    final isPartner = responder.isPartner;
    final noLogin = responder.isNonLoginable;
    final color = isPartner
        ? Colors.indigo
        : noLogin
            ? Colors.brown
            : Colors.blueGrey;

    return Tooltip(
      message: isPartner
          ? 'Partner officer: no login, used for buddy pairing only'
          : noLogin
              ? 'Non-loginable responder: no login. Joins teams and vehicle '
                  'crews and is sent with their crew.'
              : 'Responder account with login',
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: color.shade50,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: color.shade200),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              isPartner
                  ? Icons.people_outline
                  : noLogin
                      ? Icons.person_off_outlined
                      : Icons.verified_user_outlined,
              size: 15,
              color: color.shade700,
            ),
            const SizedBox(width: 6),
            Text(
              isPartner ? 'Partner' : (noLogin ? 'No Login' : 'Account'),
              style: TextStyle(
                color: color.shade800,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ResponderDataTable extends ConsumerWidget {
  final List<ResponderModel> responders;

  final int? sortColumnIndex;
  final bool sortAscending;

  const _ResponderDataTable({
    super.key,
    required this.responders,
    required this.sortColumnIndex,
    required this.sortAscending,
  });

    Future<void> _confirmDeactivate(
    BuildContext context,
    WidgetRef ref,
    ResponderModel responder,
    ) async {
    // Ask first, on fresh data: a responder who is handling an emergency, or
    // who is the last active one at the station, is not offered the
    // confirmation at all.
    final DeactivationBlock? block;

    try {
      block = await ref
          .read(dispatchProvider.notifier)
          .checkDeactivation(responder.id);
    } catch (_) {
      if (!context.mounted) return;

      SnackbarHelper.showError(
        context,
        'Could not check whether ${responder.fullName} can be deactivated. '
        'Check your connection and try again.',
      );

      return;
    }

    if (!context.mounted) return;

    if (block != null) {
      await _showDeactivationBlocked(context, responder, block);

      return;
    }

    final confirmed = await showConfirmDialog(
      context,
      title: 'Deactivate this responder?',
      message: '${responder.fullName} will no longer be available to be '
          'assigned to reports. You can activate them again at any time.',
      confirmLabel: 'Yes, Deactivate',
      cancelLabel: 'No, Keep Active',
      tone: DialogTone.warning,
    );

    if (confirmed) {
      try {
        await ref
            .read(dispatchProvider.notifier)
            .deactivateResponder(responder.id);

        if (!context.mounted) return;

        SnackbarHelper.showSuccess(
          context,
          '${responder.fullName} was deactivated.',
        );
      } on DeactivationBlockedException catch (e) {
        // The situation changed between the check and the confirmation (a
        // dispatch landed, another responder was deactivated).
        if (!context.mounted) return;

        await _showDeactivationBlocked(context, responder, e.reason);
      } catch (e) {
        if (!context.mounted) return;

        SnackbarHelper.showError(
          context,
          'Could not deactivate ${responder.fullName}. Please try again.',
        );
      }
    }
  }

  Future<void> _showDeactivationBlocked(
    BuildContext context,
    ResponderModel responder,
    DeactivationBlock reason,
  ) {
    final name = responder.fullName;

    return switch (reason) {
      DeactivationBlock.onIncident => showNoticeDialog(
          context,
          title: 'Cannot deactivate $name',
          tone: DialogTone.warning,
          message: '$name is handling an emergency right now. Deactivating '
              'them would leave that incident without its responder.\n\n'
              'Wait until the response is completed, then try again.',
        ),
      DeactivationBlock.soleActiveResponder => showNoticeDialog(
          context,
          title: 'Cannot deactivate $name',
          tone: DialogTone.warning,
          message: '$name is the only active responder at your station. '
              'Deactivating them would leave nobody who can be sent to an '
              'incident.\n\n'
              'Add or activate another responder first, then deactivate '
              '$name.',
        ),
    };
  }

  Future<void> _confirmActivate(
    BuildContext context,
    WidgetRef ref,
    ResponderModel responder,
  ) async {
    final confirmed = await showConfirmDialog(
      context,
      title: 'Activate this responder?',
      message: '${responder.fullName} will be able to be assigned to reports '
          'again.',
      confirmLabel: 'Yes, Activate',
      cancelLabel: 'No, Leave Inactive',
    );

    if (confirmed) {
      try {
        await ref
            .read(dispatchProvider.notifier)
            .activateResponder(responder.id);

        if (!context.mounted) return;

        SnackbarHelper.showSuccess(
          context,
          '${responder.fullName} was activated.',
        );
      } catch (e) {
        if (!context.mounted) return;

        SnackbarHelper.showError(
          context,
          'Could not activate ${responder.fullName}. Please try again.',
        );
      }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Always-visible horizontal scrollbar, same as the other tables.
    return HorizontalScrollArea(
      child: DataTable(
        // Rows are clickable (onSelectChanged) to open the details dialog; the
        // selection checkbox column that adds is not wanted.
        showCheckboxColumn: false,
        sortColumnIndex: sortColumnIndex,
        sortAscending: sortAscending,
        // Compact: tight gutters and shorter rows. Email and Contact Number
        // are not columns; they're in the Responder Details dialog.
        columnSpacing: 28,
        horizontalMargin: 12,
        headingRowHeight: 38,
        dataRowMinHeight: 42,
        dataRowMaxHeight: 52,
        border: TableBorder(
          verticalInside: BorderSide(
            color: AppColors.border.withValues(alpha: 0.7),
          ),
        ),
        headingRowColor: WidgetStatePropertyAll(tableHeaderFill(context)),
        headingTextStyle: const TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.w700,
          color: AppColors.slateLight,
          letterSpacing: 0.7,
        ),
        dataTextStyle: const TextStyle(fontSize: 13, color: AppColors.text1),
        columns: [
          DataColumn(
            label: const Text('CODE / BADGE'),
            onSort: (columnIndex, ascending) {
              ref
                  .read(dispatchProvider.notifier)
                  .sortResponders(
                    columnIndex,
                    ascending,
                  );
            },
          ),
          DataColumn(
            label: const Text('NAME'),
            onSort: (columnIndex, ascending) {
              ref
                  .read(dispatchProvider.notifier)
                  .sortResponders(
                    columnIndex,
                    ascending,
                  );
            },
          ),
          DataColumn(
            label: const Text('ROLE'),
            onSort: (columnIndex, ascending) {
              ref
                  .read(dispatchProvider.notifier)
                  .sortResponders(
                    columnIndex,
                    ascending,
                  );
            },
          ),
          DataColumn(
            label: const Text('STATUS'),
            onSort: (columnIndex, ascending) {
              ref
                  .read(dispatchProvider.notifier)
                  .sortResponders(
                    columnIndex,
                    ascending,
                  );
            },
          ),
          const DataColumn(label: Text('AVAILABILITY')),
          const DataColumn(label: Text('TYPE')),
          // After TYPE on purpose: the sortable columns above keep their
          // indexes (0 code, 1 name, 2 role, 3 status; see
          // filteredRespondersProvider).
          const DataColumn(label: Text('TEAM')),
          const DataColumn(label: Text('VEHICLE')),
          const DataColumn(label: Text('ACTIONS')),
        ],
        rows: responders.map((responder) {
          return DataRow(
            onSelectChanged: (_) => showResponderDetailsDialog(
              context,
              responder: responder,
            ),
            cells: [
              DataCell(Text(
                responder.codeOrBadge.isEmpty ? '—' : responder.codeOrBadge,
              )),
              DataCell(Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    responder.isPartner
                        ? responder.partnerLabel
                        : responder.fullName,
                  ),
                  if (responder.isTeamLeader && !responder.isPartner) ...[
                    const SizedBox(width: 8),
                    const TeamLeaderBadge(compact: true),
                  ],
                ],
              )),
              DataCell(Text(responder.role.displayName)),
              DataCell(
                _StatusBadge(isActive: responder.isActive),
              ),
              DataCell(_AvailabilityCell(responder: responder)),
              DataCell(_TypeBadge(responder: responder)),
              DataCell(_TeamCell(responder: responder)),
              DataCell(_VehicleCell(responder: responder)),
              DataCell(
                PopupMenuButton<ResponderAction>(
                  onSelected: (action) async {
                    switch (action) {
                      case ResponderAction.viewDetails:
                        showResponderDetailsDialog(
                          context,
                          responder: responder,
                        );
                        break;

                      case ResponderAction.edit:
                        showAppDialog(
                          context: context,
                          builder: (_) => EditResponderDialog(
                            responder: responder,
                          ),
                        );
                        break;

                      case ResponderAction.assignTeam:
                        showAppDialog(
                          context: context,
                          barrierDismissible: false,
                          builder: (_) =>
                              AssignTeamDialog(responder: responder),
                        );
                        break;

                      case ResponderAction.assignVehicle:
                        showAppDialog(
                          context: context,
                          barrierDismissible: false,
                          builder: (_) =>
                              AssignVehicleDialog(responder: responder),
                        );
                        break;

                      case ResponderAction.deactivate:
                        await _confirmDeactivate(
                          context,
                          ref,
                          responder,
                        );
                        break;

                      case ResponderAction.activate:
                        await _confirmActivate(
                          context,
                          ref,
                          responder,
                        );
                        break;
                    }
                  },
                  itemBuilder: (_) => [
                    const PopupMenuItem(
                      value: ResponderAction.viewDetails,
                      child: ListTile(
                        leading: Icon(Icons.badge_outlined),
                        title: Text('View Details'),
                      ),
                    ),
                    const PopupMenuItem(
                      value: ResponderAction.edit,
                      child: ListTile(
                        leading: Icon(Icons.edit_outlined),
                        title: Text('Edit'),
                      ),
                    ),

                    // Partner officers have no team, and an inactive
                    // account can only be taken out of one, not added.
                    if (!responder.isPartner)
                      const PopupMenuItem(
                        value: ResponderAction.assignTeam,
                        child: ListTile(
                          leading: Icon(Icons.groups_outlined),
                          title: Text('Assign to Team'),
                        ),
                      ),

                    if (!responder.isPartner)
                      const PopupMenuItem(
                        value: ResponderAction.assignVehicle,
                        child: ListTile(
                          leading: Icon(Icons.local_shipping_outlined),
                          title: Text('Change Vehicle'),
                        ),
                      ),

                    if (responder.isActive)
                      const PopupMenuItem(
                        value: ResponderAction.deactivate,
                        child: ListTile(
                          leading: Icon(Icons.block),
                          title: Text('Deactivate'),
                        ),
                      )
                    else
                      const PopupMenuItem(
                        value: ResponderAction.activate,
                        child: ListTile(
                          leading: Icon(Icons.check_circle),
                          title: Text('Activate'),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          );
        }).toList(),
      ),
    );
  }
}