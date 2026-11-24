import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/enum/emergency_type.dart';
import '/models/admin/delete_dispatcher_result.dart';
import '/models/admin/dispatcher_account_model.dart';
import '/providers/admin/dispatcher_admin_provider.dart';
import '/utils/app_colors.dart';
import '/utils/admin/department_style.dart';
import '/utils/snackbar_helper.dart';
import '/widgets/admin/create_dispatcher_dialog.dart';
import '/widgets/admin/delete_dispatcher_dialog.dart';
import '/widgets/admin/dispatcher_credentials_dialog.dart';
import '/widgets/admin/dispatcher_details_dialog.dart';
import '/widgets/admin/department_chip.dart';
import '/widgets/common/styled_data_table.dart';
import '/widgets/common/table_pagination.dart';
import '/widgets/common/dashboard_stat_card.dart';
import '/widgets/common/dialog_kit.dart';

class DispatcherAccountsView extends ConsumerStatefulWidget {
  const DispatcherAccountsView({super.key});

  @override
  ConsumerState<DispatcherAccountsView> createState() =>
      _DispatcherAccountsViewState();
}

class _DispatcherAccountsViewState
    extends ConsumerState<DispatcherAccountsView> {
  String _query = '';
  EmergencyType? _department;

  Future<void> _create() async {
    final result = await showCreateDispatcherDialog(context);

    if (!mounted || result == null) return;

    if (result.linkedExistingAccount) {
      // The person already had a verified citizen account: that same login now
      // also opens the dashboard.
      if (result.emailSent) {
        SnackbarHelper.showSuccess(
          context,
          'Dispatcher ${result.employeeId} created on their existing account. '
          'They sign in with their usual email and password.',
        );
      } else {
        await showNoticeDialog(
          context,
          title: 'Account Linked, but the Email Was Not Sent',
          message: 'Dispatcher ${result.employeeId} was created on the '
              "person's existing account. They sign in to the dashboard with "
              'their usual email and password (no new password was created), '
              'but the notification email could not be delivered.',
          tone: DialogTone.warning,
        );
      }
    } else {
      // Same pattern as responder creation: show the sign-in details once,
      // with a copy button, whether or not the email went out.
      await showDispatcherCredentialsDialog(
        context,
        fullName: result.fullName,
        contactEmail: result.contactEmail,
        result: result,
      );
    }
  }

  Future<void> _delete(DispatcherAccount account) async {
    final confirmed = await showDeleteDispatcherDialog(context, account);

    if (!confirmed || !mounted) return;

    // The server counts the agency's dispatchers and deletes in one
    // transaction; the confirmation dialog is already closed at this point.
    final outcome = await ref
        .read(dispatcherAdminProvider.notifier)
        .deleteDispatcher(account);

    if (!mounted) return;

    switch (outcome.status) {
      case DeleteDispatcherStatus.deleted:
        if (outcome.loginKept) {
          SnackbarHelper.showSuccess(
            context,
            'Dispatcher ${account.employeeId} removed. Their login was kept '
            'because it is also their citizen account.',
          );
        } else if (outcome.authAccountRemoved) {
          SnackbarHelper.showSuccess(
            context,
            'Dispatcher ${account.employeeId} deleted.',
          );
        } else {
          SnackbarHelper.showWarning(
            context,
            'Dispatcher ${account.employeeId} was removed, but their login '
            'could not be deleted. Remove it in Firebase Authentication.',
          );
        }
      case DeleteDispatcherStatus.blockedLastDispatcher:
        await showCannotDeleteDispatcherDialog(
          context,
          outcome.message ?? kLastDispatcherMessage,
        );
      case DeleteDispatcherStatus.failed:
        SnackbarHelper.showError(
          context,
          outcome.message ?? 'Failed to delete the dispatcher.',
        );
    }
  }

  List<DispatcherAccount> _filter(List<DispatcherAccount> all) {
    final q = _query.trim().toLowerCase();

    return all.where((d) {
      if (_department != null && d.department != _department) return false;
      if (q.isEmpty) return true;

      return d.fullName.toLowerCase().contains(q) ||
          d.email.toLowerCase().contains(q) ||
          d.employeeId.toLowerCase().contains(q) ||
          d.assignedAgencyName.toLowerCase().contains(q);
    }).toList();
  }

  /// "—" until the list has loaded, so a 0 is always a real zero.
  Widget _buildKpis(List<DispatcherAccount>? list) {
    String count(bool Function(DispatcherAccount) test) =>
        list == null ? '—' : '${list.where(test).length}';

    return DashboardStatRow(
      cards: [
        DashboardStatCard(
          icon: Icons.support_agent_outlined,
          iconBg: AppColors.rowHover,
          iconColor: AppColors.slateLight,
          value: list == null ? '—' : '${list.length}',
          label: 'Dispatchers',
          note: 'All departments',
        ),
        DashboardStatCard(
          icon: Icons.local_police_outlined,
          iconBg: AppColors.activeBg,
          iconColor: AppColors.active,
          value: count((d) => d.department == EmergencyType.police),
          label: 'Police',
        ),
        DashboardStatCard(
          icon: Icons.local_fire_department_outlined,
          iconBg: AppColors.urgentBg,
          iconColor: AppColors.urgent,
          value: count((d) => d.department == EmergencyType.fire),
          label: 'Fire',
        ),
        DashboardStatCard(
          icon: Icons.medical_services_outlined,
          iconBg: AppColors.successBg,
          iconColor: AppColors.success,
          value: count((d) => d.department == EmergencyType.medical),
          label: 'Medical & Rescue',
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final accounts = ref.watch(dispatcherAccountsProvider);
    final deletingUids = ref.watch(
      dispatcherAdminProvider.select((s) => s.deletingUids),
    );

    return SingleChildScrollView(
      padding: const EdgeInsets.all(28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildKpis(accounts.value),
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
                width: 320,
                child: TextField(
                  onChanged: (v) => setState(() => _query = v),
                  decoration: const InputDecoration(
                    hintText: 'Search name, email or employee ID',
                    prefixIcon: Icon(Icons.search),
                    isDense: true,
                    filled: true,
                    fillColor: Colors.white,
                    border: OutlineInputBorder(),
                  ),
                ),
              ),
              SizedBox(
                width: 190,
                child: DropdownButtonFormField<EmergencyType?>(
                  initialValue: _department,
                  isDense: true,
                  decoration: const InputDecoration(
                    filled: true,
                    fillColor: Colors.white,
                    border: OutlineInputBorder(),
                  ),
                  items: [
                    const DropdownMenuItem(
                      value: null,
                      child: Text('All departments'),
                    ),
                    for (final type in EmergencyType.values)
                      DropdownMenuItem(value: type, child: Text(type.label)),
                  ],
                  onChanged: (v) => setState(() => _department = v),
                ),
              ),
                ],
              ),
              ElevatedButton.icon(
                onPressed: _create,
                icon: const Icon(Icons.person_add_alt_1, size: 18),
                label: const Text('Create Dispatcher'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.brand,
                  foregroundColor: Colors.white,
                  minimumSize: const Size(0, 44),
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),
          accounts.when(
            loading: () => const Padding(
              padding: EdgeInsets.all(48),
              child: Center(child: CircularProgressIndicator()),
            ),
            error: (e, _) => Padding(
              padding: const EdgeInsets.all(24),
              child: Text(
                'Could not load dispatchers. Check your Firestore rules.\n$e',
                style: const TextStyle(color: AppColors.error),
              ),
            ),
            data: (all) => _Table(
              resetKey: Object.hash(_query, _department),
              rows: _filter(all),
              total: all.length,
              deletingUids: deletingUids,
              onDelete: _delete,
            ),
          ),
        ],
      ),
    );
  }
}

class _Table extends StatelessWidget {
  /// Changes when the search or department filter does, to return to page 1.
  final Object resetKey;
  final List<DispatcherAccount> rows;
  final int total;
  final Set<String> deletingUids;
  final ValueChanged<DispatcherAccount> onDelete;

  const _Table({
    required this.resetKey,
    required this.rows,
    required this.total,
    required this.deletingUids,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
            child: Text(
              'Showing ${rows.length} of $total dispatchers',
              style: const TextStyle(fontSize: 12, color: AppColors.text2),
            ),
          ),
          if (rows.isEmpty)
            const Padding(
              padding: EdgeInsets.all(32),
              child: Center(child: Text('No dispatchers found.')),
            )
          else
            PaginatedTableView<DispatcherAccount>(
              items: rows,
              resetKey: resetKey,
              // Email, Contact and Created are in the details dialog (click a
              // row); the table keeps only what's needed to find a dispatcher.
              builder: (context, pageItems) => StyledDataTable(
                showCheckboxColumn: false,
                columns: [
                  tableColumn('Employee ID'),
                  tableColumn('Name'),
                  tableColumn('Department'),
                  tableColumn('Agency'),
                  tableColumn('Actions'),
                ],
                rows: [
                  for (final d in pageItems)
                    DataRow(
                      onSelectChanged: (_) => showDispatcherDetailsDialog(
                        context,
                        dispatcher: d,
                      ),
                      cells: [
                        DataCell(Text(d.employeeId)),
                        DataCell(Text(d.fullName)),
                        DataCell(DepartmentChip(type: d.department)),
                        DataCell(
                          Text(
                            d.assignedAgencyName.isEmpty
                                ? '—'
                                : d.assignedAgencyName,
                          ),
                        ),
                        DataCell(
                          deletingUids.contains(d.uid)
                              ? const SizedBox(
                                  width: 20,
                                  height: 20,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : IconButton(
                                  tooltip: 'Delete dispatcher',
                                  icon: const Icon(
                                    Icons.delete_outline,
                                    color: AppColors.error,
                                  ),
                                  onPressed: () => onDelete(d),
                                ),
                        ),
                      ],
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}