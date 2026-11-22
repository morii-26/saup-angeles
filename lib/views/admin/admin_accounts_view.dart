import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/models/admin/admin_privilege.dart';
import '/models/admin/sub_admin_account_model.dart';
import '/providers/admin/sub_admin_provider.dart';
import '/utils/app_colors.dart';
import '/utils/snackbar_helper.dart';
import '/widgets/admin/create_sub_admin_dialog.dart';
import '/widgets/admin/edit_sub_admin_privileges_dialog.dart';
import '/widgets/admin/sub_admin_credentials_dialog.dart';
import '/widgets/common/dashboard_stat_card.dart';
import '/widgets/common/dialog_kit.dart';
import '/widgets/common/styled_data_table.dart';
import '/widgets/common/table_pagination.dart';

/// Admin Accounts: the primary Super Admin creates sub-role accounts here and
/// chooses, privilege by privilege, what each one may use.
class AdminAccountsView extends ConsumerStatefulWidget {
  const AdminAccountsView({super.key});

  @override
  ConsumerState<AdminAccountsView> createState() => _AdminAccountsViewState();
}

class _AdminAccountsViewState extends ConsumerState<AdminAccountsView> {
  String _query = '';

  Future<void> _create() async {
    final result = await showCreateSubAdminDialog(context);

    if (!mounted || result == null) return;

    await showSubAdminCredentialsDialog(context, result: result);
  }

  Future<void> _edit(SubAdminAccount account) async {
    final saved = await showEditSubAdminPrivilegesDialog(
      context,
      account: account,
    );

    if (!mounted || saved != true) return;

    SnackbarHelper.showSuccess(
      context,
      'Privileges updated for ${account.fullName}.',
    );
  }

  Future<void> _resend(SubAdminAccount account) async {
    final confirmed = await showConfirmDialog(
      context,
      title: 'Resend the sign-in email?',
      message: 'A new first password is created and emailed to '
          '${account.email}. The earlier one stops working.',
      confirmLabel: 'Resend email',
      cancelLabel: 'Cancel',
      tone: DialogTone.info,
    );

    if (!confirmed || !mounted) return;

    final outcome =
        await ref.read(subAdminProvider.notifier).resendCredentials(account);

    if (!mounted) return;

    final result = outcome.result;

    if (result == null) {
      SnackbarHelper.showError(
        context,
        outcome.message ?? 'Failed to resend the sign-in email.',
      );

      return;
    }

    if (result.emailSent) {
      SnackbarHelper.showSuccess(
        context,
        'A new sign-in email was sent to ${account.email}.',
      );

      return;
    }

    // Not delivered: the new password exists nowhere else, so show it.
    await showSubAdminCredentialsDialog(
      context,
      title: 'New Sign-In Details',
      result: CreateSubAdminResult(
        uid: account.uid,
        loginCode: account.loginCode,
        loginEmail: account.loginEmail,
        privileges: account.privileges,
        temporaryPassword: result.temporaryPassword ?? '',
        fullName: account.fullName,
        contactEmail: account.email,
      ),
    );
  }

  Future<void> _remove(SubAdminAccount account) async {
    final confirmed = await showConfirmDialog(
      context,
      title: 'Remove this account?',
      message: '${account.fullName} (${account.loginCode}) loses access '
          'straight away and is signed out everywhere. This cannot be undone.',
      confirmLabel: 'Remove account',
      cancelLabel: 'Keep it',
      tone: DialogTone.danger,
    );

    if (!confirmed || !mounted) return;

    final outcome =
        await ref.read(subAdminProvider.notifier).removeSubAdmin(account);

    if (!mounted) return;

    if (!outcome.success) {
      SnackbarHelper.showError(
        context,
        outcome.message ?? 'Failed to remove the account.',
      );
    } else if (!outcome.loginDeleted) {
      SnackbarHelper.showWarning(
        context,
        '${account.fullName} was removed, but their login could only be '
        'disabled. Delete it in Firebase Authentication.',
      );
    } else {
      SnackbarHelper.showSuccess(
        context,
        '${account.fullName} was removed.',
      );
    }
  }

  List<SubAdminAccount> _filter(List<SubAdminAccount> all) {
    final q = _query.trim().toLowerCase();

    if (q.isEmpty) return all;

    return all.where((a) {
      return a.fullName.toLowerCase().contains(q) ||
          a.email.toLowerCase().contains(q) ||
          a.loginCode.toLowerCase().contains(q);
    }).toList();
  }

  /// "—" until the list has loaded, so a 0 is always a real zero.
  Widget _buildKpis(List<SubAdminAccount>? list) {
    return DashboardStatRow(
      cards: [
        DashboardStatCard(
          icon: Icons.admin_panel_settings_outlined,
          iconBg: AppColors.activeBg,
          iconColor: AppColors.active,
          value: list == null ? '—' : '${list.length}',
          label: 'Sub-role accounts',
          note: 'Besides the primary Super Admin',
        ),
        DashboardStatCard(
          icon: Icons.hourglass_empty_outlined,
          iconBg: AppColors.warningBg,
          iconColor: AppColors.warning,
          value: list == null
              ? '—'
              : '${list.where((a) => a.mustChangePassword).length}',
          label: 'Not signed in yet',
          note: 'Still on the first password',
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final accounts = ref.watch(subAdminAccountsProvider);
    final busyUids = ref.watch(subAdminProvider.select((s) => s.busyUids));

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
              SizedBox(
                width: 320,
                child: TextField(
                  onChanged: (v) => setState(() => _query = v),
                  decoration: const InputDecoration(
                    hintText: 'Search name, email or login code',
                    prefixIcon: Icon(Icons.search),
                    isDense: true,
                    filled: true,
                    fillColor: Colors.white,
                    border: OutlineInputBorder(),
                  ),
                ),
              ),
              ElevatedButton.icon(
                onPressed: _create,
                icon: const Icon(Icons.person_add_alt_1, size: 18),
                label: const Text('Create Sub-Role Account'),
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
                'Could not load the accounts. Check your Firestore rules.\n$e',
                style: const TextStyle(color: AppColors.error),
              ),
            ),
            data: (all) => _Table(
              resetKey: _query,
              rows: _filter(all),
              total: all.length,
              busyUids: busyUids,
              onEdit: _edit,
              onRemove: _remove,
              onResend: _resend,
            ),
          ),
        ],
      ),
    );
  }
}

class _Table extends StatelessWidget {
  /// Changes when the search does, to return to page 1.
  final Object resetKey;
  final List<SubAdminAccount> rows;
  final int total;
  final Set<String> busyUids;
  final ValueChanged<SubAdminAccount> onEdit;
  final ValueChanged<SubAdminAccount> onRemove;
  final ValueChanged<SubAdminAccount> onResend;

  const _Table({
    required this.resetKey,
    required this.rows,
    required this.total,
    required this.busyUids,
    required this.onEdit,
    required this.onRemove,
    required this.onResend,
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
              'Showing ${rows.length} of $total accounts',
              style: const TextStyle(fontSize: 12, color: AppColors.text2),
            ),
          ),
          if (rows.isEmpty)
            Padding(
              padding: const EdgeInsets.all(32),
              child: Center(
                child: Text(
                  total == 0
                      ? 'No sub-role accounts yet. Create one to share part '
                          'of the Super Admin work.'
                      : 'No accounts match your search.',
                  textAlign: TextAlign.center,
                ),
              ),
            )
          else
            PaginatedTableView<SubAdminAccount>(
              items: rows,
              resetKey: resetKey,
              // Email and contact number are in the edit dialog (click a
              // row); the table keeps only what is needed to find an account.
              builder: (context, pageItems) => StyledDataTable(
                showCheckboxColumn: false,
                columns: [
                  tableColumn('Login Code'),
                  tableColumn('Name'),
                  tableColumn('Access'),
                  tableColumn('Actions'),
                ],
                rows: [
                  for (final a in pageItems)
                    DataRow(
                      onSelectChanged: (_) => onEdit(a),
                      cells: [
                        DataCell(Text(a.loginCode.isEmpty ? '—' : a.loginCode)),
                        DataCell(Text(a.fullName)),
                        DataCell(_AccessSummary(privileges: a.privileges)),
                        DataCell(
                          busyUids.contains(a.uid)
                              ? const SizedBox(
                                  width: 20,
                                  height: 20,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    // Only until their first sign-in: after
                                    // that they own their password.
                                    if (a.mustChangePassword)
                                      IconButton(
                                        tooltip: 'Resend sign-in email',
                                        icon: const Icon(
                                          Icons.forward_to_inbox_outlined,
                                        ),
                                        onPressed: () => onResend(a),
                                      ),
                                    IconButton(
                                      tooltip: 'Edit privileges',
                                      icon: const Icon(Icons.tune_outlined),
                                      onPressed: () => onEdit(a),
                                    ),
                                    IconButton(
                                      tooltip: 'Remove account',
                                      icon: const Icon(
                                        Icons.delete_outline,
                                        color: AppColors.error,
                                      ),
                                      onPressed: () => onRemove(a),
                                    ),
                                  ],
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

/// "5 of 9 privileges", with the full list in the tooltip.
class _AccessSummary extends StatelessWidget {
  const _AccessSummary({required this.privileges});

  final Set<AdminPrivilege> privileges;

  @override
  Widget build(BuildContext context) {
    final labels = [
      for (final p in AdminPrivilege.values)
        if (privileges.contains(p)) p.label,
    ];

    return Tooltip(
      message: labels.isEmpty ? 'Dashboard and Profile only' : labels.join('\n'),
      child: Text(
        '${privileges.length} of ${AdminPrivilege.values.length} privileges',
        style: TextStyle(
          fontWeight: FontWeight.w600,
          color: privileges.isEmpty ? AppColors.warning : AppColors.text1,
        ),
      ),
    );
  }
}
