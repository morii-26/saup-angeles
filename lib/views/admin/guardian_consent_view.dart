import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/enum/consent_status.dart';
import '/models/admin/citizen_user_model.dart';
import '/providers/admin/guardian_consent_provider.dart';
import '/state/admin/guardian_consent_state.dart';
import '/utils/app_colors.dart';
import '/utils/snackbar_helper.dart';
import '/widgets/common/styled_data_table.dart';
import '/widgets/common/table_pagination.dart';
import '/widgets/common/dashboard_stat_card.dart';
import '/widgets/common/dialog_kit.dart';

/// Guardian Consent monitor. View-only: the consent emails and the guardian's
/// answer are handled outside the dashboard, so the Super Admin just watches
/// each minor's status and can reset the send counter once it is used up.
class GuardianConsentView extends ConsumerWidget {
  const GuardianConsentView({super.key});

  Future<void> _reset(
    BuildContext context,
    WidgetRef ref,
    CitizenUser user,
  ) async {
    final max = GuardianConsentFields.maxSends;

    final ok = await showConfirmDialog(
      context,
      title: 'Reset the email limit?',
      message: '${user.fullName.isEmpty ? 'This minor' : user.fullName} has '
          'used all $max consent emails to ${user.guardianContact}.\n\n'
          'Resetting sets the count back to 0/$max, so up to $max more '
          'emails can be sent.',
      confirmLabel: 'Yes, Reset Limit',
      cancelLabel: 'No, Leave It',
    );

    if (!ok || !context.mounted) return;

    final error =
        await ref.read(guardianConsentProvider.notifier).resetSendLimit(user);

    if (!context.mounted) return;

    if (error != null) {
      SnackbarHelper.showError(context, error);
    } else {
      SnackbarHelper.showSuccess(context, 'The email limit was reset to 0.');
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final vm = ref.read(guardianConsentProvider.notifier);
    final state = ref.watch(guardianConsentProvider);
    final all = ref.watch(minorUsersProvider).value ?? const <CitizenUser>[];
    final filtered = ref.watch(filteredMinorUsersProvider);
    final max = GuardianConsentFields.maxSends;

    int count(bool Function(CitizenUser) test) => all.where(test).length;

    Widget chip(String label, ConsentFilter f) => Padding(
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
                icon: Icons.hourglass_top_rounded,
                iconBg: AppColors.warningBg,
                iconColor: AppColors.warning,
                value: '${count((u) => u.consentStatus == ConsentStatusEnum.pending)}',
                label: 'Pending',
                note: 'Guardian has not responded',
              ),
              DashboardStatCard(
                icon: Icons.check_circle_outline,
                iconBg: AppColors.successBg,
                iconColor: AppColors.success,
                value: '${count((u) => u.consentStatus == ConsentStatusEnum.approved)}',
                label: 'Approved',
              ),
              DashboardStatCard(
                icon: Icons.undo_rounded,
                iconBg: AppColors.rowHover,
                iconColor: AppColors.slateLight,
                value: '${count((u) => u.consentStatus == ConsentStatusEnum.revoked)}',
                label: 'Revoked',
              ),
              DashboardStatCard(
                icon: Icons.mark_email_unread_outlined,
                iconBg: AppColors.urgentBg,
                iconColor: AppColors.urgent,
                value: '${count((u) => u.consentLimitReached)}',
                label: 'Limit Reached',
                note: 'Send limit needs a reset',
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
                  chip('All (${all.length})', ConsentFilter.all),
                  chip(
                    'Pending (${count((u) => u.consentStatus == ConsentStatusEnum.pending)})',
                    ConsentFilter.pending,
                  ),
                  chip(
                    'Approved (${count((u) => u.consentStatus == ConsentStatusEnum.approved)})',
                    ConsentFilter.approved,
                  ),
                  chip(
                    'Revoked (${count((u) => u.consentStatus == ConsentStatusEnum.revoked)})',
                    ConsentFilter.revoked,
                  ),
                  chip(
                    'Limit reached (${count((u) => u.consentLimitReached)})',
                    ConsentFilter.limitReached,
                  ),
                ],
              ),
              SizedBox(
                width: 320,
                child: TextField(
                  onChanged: vm.setQuery,
                  decoration: const InputDecoration(
                    hintText: 'Search minor, guardian or email',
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
                      child: Center(
                        child: Text('No guardian consent requests match.'),
                      ),
                    )
                  : PaginatedTableView<CitizenUser>(
                      items: rows,
                      // Back to page 1 when the filter changes.
                      resetKey: state.filter,
                      builder: (context, pageItems) => StyledDataTable(
                      showCheckboxColumn: false,
                      columns: [
                        tableColumn('Minor'),
                        tableColumn('Guardian'),
                        tableColumn('Relationship'),
                        tableColumn('Consent Status'),
                        tableColumn('Send Count'),
                        tableColumn('Actions'),
                      ],
                      rows: [
                        for (final u in pageItems)
                          DataRow(
                            cells: [
                              DataCell(
                                Text(u.fullName.isEmpty ? '-' : u.fullName),
                              ),
                              DataCell(_GuardianCell(user: u)),
                              DataCell(
                                Text(u.guardianRelationship?.label ?? '-'),
                              ),
                              DataCell(ConsentStatusChip(status: u.consentStatus)),
                              DataCell(
                                Text(
                                  '${u.consentSendCount}/$max',
                                  style: TextStyle(
                                    fontWeight: FontWeight.w600,
                                    color: u.consentLimitReached
                                        ? AppColors.error
                                        : null,
                                  ),
                                ),
                              ),
                              DataCell(
                                // Only a used-up limit has an action.
                                u.consentLimitReached
                                    ? ElevatedButton(
                                        onPressed:
                                            state.updating.contains(u.uid)
                                                ? null
                                                : () => _reset(context, ref, u),
                                        style: ElevatedButton.styleFrom(
                                          backgroundColor: AppColors.brand,
                                          foregroundColor: Colors.white,
                                          minimumSize: const Size(0, 36),
                                        ),
                                        child: const Text('Reset Send Limit'),
                                      )
                                    : const SizedBox.shrink(),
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

class _GuardianCell extends StatelessWidget {
  final CitizenUser user;

  const _GuardianCell({required this.user});

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          user.guardianName.isEmpty ? '-' : user.guardianName,
          style: const TextStyle(fontWeight: FontWeight.w600),
        ),
        SelectableText(
          user.guardianContact.isEmpty ? '-' : user.guardianContact,
          style: const TextStyle(fontSize: 11, color: AppColors.text2),
        ),
      ],
    );
  }
}

/// Pending / approved / revoked / not required, as a coloured badge.
class ConsentStatusChip extends StatelessWidget {
  final ConsentStatusEnum status;

  const ConsentStatusChip({super.key, required this.status});

  @override
  Widget build(BuildContext context) {
    final color = switch (status) {
      ConsentStatusEnum.approved => AppColors.success,
      ConsentStatusEnum.revoked => AppColors.error,
      ConsentStatusEnum.pending => AppColors.priorityMedium,
      ConsentStatusEnum.notRequired => AppColors.text3,
    };

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        status.label,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: color,
        ),
      ),
    );
  }
}
