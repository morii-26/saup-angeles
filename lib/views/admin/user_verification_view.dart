import 'package:flutter/material.dart';
import '/services/clock/app_clock.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/models/admin/citizen_user_model.dart';
import '/providers/admin/user_verification_provider.dart';
import '/state/admin/user_verification_state.dart';
import '/utils/app_colors.dart';
import '/widgets/admin/user_review_dialog.dart';
import '/widgets/admin/waiting_time_chip.dart';
import '/widgets/common/styled_data_table.dart';
import '/widgets/common/table_pagination.dart';
import '/widgets/common/dashboard_stat_card.dart';

class UserVerificationView extends ConsumerWidget {
  const UserVerificationView({super.key});

  String _date(DateTime? d) => d == null
      ? '-'
      : '${d.year}-${d.month.toString().padLeft(2, '0')}-'
          '${d.day.toString().padLeft(2, '0')}';

  String _dateTime(DateTime d) =>
      '${_date(d)} ${d.hour.toString().padLeft(2, '0')}:'
      '${d.minute.toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final vm = ref.read(userVerificationProvider.notifier);
    final state = ref.watch(userVerificationProvider);
    // The queue: set-up accounts only (isSetup == true).
    final all =
        ref.watch(verificationQueueUsersProvider).value ?? const <CitizenUser>[];
    final filtered = ref.watch(filteredCitizenUsersProvider);

    final verified = all.where((u) => u.isVerified).length;
    final rejected = all.where((u) => u.isRejected).length;
    // Same number as the badge on the sidebar tab.
    final pending = ref.watch(pendingVerificationCountProvider);
    // Ticks every minute so "Waiting 18h" and its colour stay current.
    final now = ref.watch(waitingClockProvider).value ?? AppClock.now();

    Widget chip(String label, VerificationFilter f) => Padding(
          padding: const EdgeInsets.only(right: 8),
          child: ChoiceChip(
            label: Text(label),
            selected: state.filter == f,
            onSelected: (_) => vm.setFilter(f),
          ),
        );

    return SingleChildScrollView(
      padding: const EdgeInsets.all(28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          DashboardStatRow(
            cards: [
              DashboardStatCard(
                icon: Icons.pending_actions_outlined,
                iconBg: AppColors.urgentBg,
                iconColor: AppColors.urgent,
                value: '$pending',
                label: 'Pending Review',
                note: 'Waiting for a decision',
              ),
              DashboardStatCard(
                icon: Icons.verified_user_outlined,
                iconBg: AppColors.successBg,
                iconColor: AppColors.success,
                value: '$verified',
                label: 'Verified',
              ),
              DashboardStatCard(
                icon: Icons.block_outlined,
                iconBg: AppColors.warningBg,
                iconColor: AppColors.warning,
                value: '$rejected',
                label: 'Rejected',
              ),
              DashboardStatCard(
                icon: Icons.groups_outlined,
                iconBg: AppColors.rowHover,
                iconColor: AppColors.slateLight,
                value: '${all.length}',
                label: 'In Queue',
                note: 'Accounts that finished set-up',
              ),
            ],
          ),
          const SizedBox(height: 20),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: 12,
            children: [
              Wrap(
                runSpacing: 8,
                children: [
                  chip('Pending ($pending)', VerificationFilter.pending),
                  chip('Verified ($verified)', VerificationFilter.verified),
                  chip('Rejected ($rejected)', VerificationFilter.rejected),
                  chip('All (${all.length})', VerificationFilter.all),
                ],
              ),
              SizedBox(
                width: 320,
                child: TextField(
                  onChanged: vm.setQuery,
                  decoration: const InputDecoration(
                    hintText: 'Search name, email, phone or UID',
                    prefixIcon: Icon(Icons.search),
                    isDense: true,
                    filled: true,
                    fillColor: Colors.white,
                    border: OutlineInputBorder(),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),
          filtered.when(
            loading: () => const Padding(
              padding: EdgeInsets.all(48),
              child: Center(child: CircularProgressIndicator()),
            ),
            error: (e, _) => Padding(
              padding: const EdgeInsets.all(24),
              child: Text(
                'Could not load users. Check your Firestore rules.\n$e',
                style: const TextStyle(color: AppColors.error),
              ),
            ),
            data: (rows) => Container(
              width: double.infinity,
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppColors.border),
              ),
              child: rows.isEmpty
                  ? const Padding(
                      padding: EdgeInsets.all(32),
                      child: Center(child: Text('No users match.')),
                    )
                  : PaginatedTableView<CitizenUser>(
                      items: rows,
                      // Back to page 1 when the filter changes.
                      resetKey: state.filter,
                      builder: (context, pageItems) => StyledDataTable(
                        showCheckboxColumn: false,
                        columns: [
                          tableColumn('Name'),
                          tableColumn('Email'),
                          tableColumn('Phone'),
                          tableColumn('Registered'),
                          tableColumn('Waiting Time'),
                          tableColumn('Documents'),
                          tableColumn('Status'),
                          tableColumn(''),
                        ],
                        rows: [
                          for (final u in pageItems)
                            DataRow(
                              onSelectChanged: (_) =>
                                  showUserReviewDialog(context, u),
                              cells: [
                                DataCell(
                                  Text(u.fullName.isEmpty ? '-' : u.fullName),
                                ),
                                DataCell(Text(u.email.isEmpty ? '-' : u.email)),
                                DataCell(Text(u.phone.isEmpty ? '-' : u.phone)),
                                DataCell(Text(_date(u.createdAt))),
                                DataCell(
                                  // Only accounts still waiting have a wait.
                                  u.isPending && u.waitingSince != null
                                      ? WaitingTimeChip(
                                          waited: now.difference(
                                            u.waitingSince!,
                                          ),
                                          tooltip: 'Waiting since '
                                              '${_dateTime(u.waitingSince!)}',
                                        )
                                      : const Text('-'),
                                ),
                                DataCell(Text('${u.credentials.length}')),
                                DataCell(
                                  VerificationChip(
                                    verified: u.isVerified,
                                    rejected: u.isRejected,
                                  ),
                                ),
                                DataCell(
                                  u.isRejected
                                      // Rejected rows have one action.
                                      ? ElevatedButton(
                                          onPressed: state.updating
                                                  .contains(u.uid)
                                              ? null
                                              : () => revokeRejectionFlow(
                                                    context,
                                                    ref,
                                                    u,
                                                  ),
                                          style: ElevatedButton.styleFrom(
                                            backgroundColor: AppColors.brand,
                                            foregroundColor: Colors.white,
                                            minimumSize: const Size(0, 36),
                                          ),
                                          child: const Text('Revoke Rejection'),
                                        )
                                      : TextButton(
                                          onPressed: () =>
                                              showUserReviewDialog(context, u),
                                          child: Text(
                                            u.isVerified ? 'View' : 'Review',
                                          ),
                                        ),
                                ),
                              ],
                            ),
                        ],
                      ),
),
            ),
          ),
        ],
      ),
    );
  }
}