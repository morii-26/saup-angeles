import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '/models/admin/citizen_user_model.dart';
import '/providers/admin/prank_appeal_provider.dart';
import '/utils/app_colors.dart';
import '/utils/snackbar_helper.dart';
import '/utils/title_case.dart';
import '/widgets/common/dialog_kit.dart';

/// Prank Appeals: accounts locked for repeated prank reports. A Super Admin
/// reviews the reports that were flagged and can lift the lock. Lifting
/// unlocks the account and restarts its strike count (earlier flags stay on
/// record but no longer count).
class PrankAppealsView extends ConsumerWidget {
  const PrankAppealsView({super.key});

  Future<void> _lift(
    BuildContext context,
    WidgetRef ref,
    CitizenUser user,
  ) async {
    final name = user.fullName.isEmpty ? 'This account' : user.fullName;

    final ok = await showConfirmDialog(
      context,
      title: 'Lift this lock?',
      message: '$name will be able to log in and send reports again.\n\n'
          'Their earlier prank flags stay on record, but the strike count '
          'starts again from zero: their next prank report gives a warning, '
          'not another lock.',
      confirmLabel: 'Yes, Lift Lock',
      cancelLabel: 'No, Keep Locked',
      tone: DialogTone.warning,
    );

    if (!ok || !context.mounted) return;

    final error = await ref.read(prankAppealProvider.notifier).liftLock(user);

    if (!context.mounted) return;

    if (error != null) {
      SnackbarHelper.showError(context, error);
    } else {
      SnackbarHelper.showSuccess(context, 'The lock was lifted.');
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final vm = ref.read(prankAppealProvider.notifier);
    final updating = ref.watch(prankAppealProvider.select((s) => s.updating));
    final rows = ref.watch(filteredPrankLockedUsersProvider);

    return SingleChildScrollView(
      padding: const EdgeInsets.all(28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Align(
            alignment: Alignment.centerRight,
            child: SizedBox(
              width: 320,
              child: TextField(
                onChanged: vm.setQuery,
                decoration: const InputDecoration(
                  hintText: 'Search name, email or phone',
                  prefixIcon: Icon(Icons.search),
                  isDense: true,
                  filled: true,
                  fillColor: Colors.white,
                  border: OutlineInputBorder(),
                ),
              ),
            ),
          ),
          const SizedBox(height: 20),
          rows.when(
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
            data: (users) => users.isEmpty
                ? Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(32),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: AppColors.border),
                    ),
                    child: const Center(
                      child: Text('No accounts are locked for prank reports.'),
                    ),
                  )
                : Column(
                    children: [
                      for (final user in users)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 16),
                          child: _AppealCard(
                            user: user,
                            busy: updating.contains(user.uid),
                            onLift: () => _lift(context, ref, user),
                          ),
                        ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}

class _AppealCard extends ConsumerWidget {
  final CitizenUser user;
  final bool busy;
  final VoidCallback onLift;

  const _AppealCard({
    required this.user,
    required this.busy,
    required this.onLift,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final flagged = ref.watch(flaggedReportsProvider(user.uid));
    final locked = user.deactivatedAt;

    final contact = [
      if (user.email.isNotEmpty) user.email,
      if (user.phone.isNotEmpty) user.phone,
    ].join('  ·  ');

    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.border),
      ),
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: 12,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    user.fullName.isEmpty ? 'Unnamed account' : user.fullName,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  if (contact.isNotEmpty)
                    SelectableText(
                      contact,
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppColors.text2,
                      ),
                    ),
                  const SizedBox(height: 6),
                  Text(
                    [
                      '${user.prankStrikes} prank '
                          'report${user.prankStrikes == 1 ? '' : 's'}',
                      if (locked != null)
                        'locked ${DateFormat('d MMM y, h:mm a').format(locked.toLocal())}',
                    ].join('  ·  '),
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: AppColors.error,
                    ),
                  ),
                ],
              ),
              ElevatedButton.icon(
                onPressed: busy ? null : onLift,
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.brand,
                  foregroundColor: Colors.white,
                  minimumSize: const Size(0, 40),
                ),
                icon: busy
                    ? const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Icon(Icons.lock_open_rounded, size: 18),
                label: Text(busy ? 'Lifting…' : 'Lift Lock'),
              ),
            ],
          ),
          const SizedBox(height: 14),
          const Text(
            'Flagged reports',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: AppColors.text2,
            ),
          ),
          const SizedBox(height: 6),
          flagged.when(
            loading: () => const Padding(
              padding: EdgeInsets.symmetric(vertical: 8),
              child: LinearProgressIndicator(),
            ),
            error: (e, _) => Text(
              'Could not load the flagged reports.',
              style: const TextStyle(color: AppColors.error, fontSize: 12),
            ),
            data: (reports) => reports.isEmpty
                ? const Text(
                    'No flagged reports found.',
                    style: TextStyle(fontSize: 13, color: AppColors.text2),
                  )
                : Column(
                    children: [
                      for (final report in reports)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 4),
                          child: Row(
                            children: [
                              const Icon(
                                Icons.report_gmailerrorred,
                                size: 16,
                                color: AppColors.priorityHigh,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  '${report.referenceNumber}  ·  '
                                  '${toTitleCase(report.emergencyType.name)}',
                                  style: const TextStyle(fontSize: 13),
                                ),
                              ),
                              if (report.prankFlaggedAt != null)
                                Text(
                                  DateFormat('d MMM y').format(
                                    report.prankFlaggedAt!.toLocal(),
                                  ),
                                  style: const TextStyle(
                                    fontSize: 12,
                                    color: AppColors.text2,
                                  ),
                                ),
                            ],
                          ),
                        ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}
