import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/enum/verification_status.dart';
import '/providers/reporter_verification_provider.dart';
import '/widgets/common/dialog_kit.dart';

/// Green "Verified Account" or grey "Unverified" pill for the reporter.
///
///  * approved                     -> green "Verified Account"
///  * pending                      -> grey  "Unverified"
///  * rejected                     -> grey  "Unverified (Rejected)"
///  * no account (guest / SMS)     -> grey  "No Account (Guest)"
///  * still loading / read failed  -> grey  "Checking…" / "Status Unavailable"
///
/// Used by the report dialog of BOTH dashboards, so they always agree.
class ReporterVerificationBadge extends ConsumerWidget {
  const ReporterVerificationBadge({super.key, required this.userID});

  final String userID;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (userID.trim().isEmpty) return _guest();

    final account = ref.watch(reporterAccountProvider(userID.trim()));

    return account.when(
      loading: () => const DialogStatusBadge(
        label: 'Checking…',
        icon: Icons.hourglass_empty,
      ),
      error: (_, _) => const Tooltip(
        message: 'The verification status could not be loaded.',
        child: DialogStatusBadge(
          label: 'Status Unavailable',
          icon: Icons.error_outline,
        ),
      ),
      data: (value) {
        if (value == null) return _guest();

        switch (value.verificationStatus) {
          case VerificationStatusEnum.approved:
            return const Tooltip(
              message: 'A Super Admin has verified this reporter\'s account.',
              child: DialogStatusBadge(
                label: 'Verified Account',
                tone: DialogTone.success,
                icon: Icons.verified,
              ),
            );
          case VerificationStatusEnum.rejected:
            return const Tooltip(
              message: 'This reporter\'s verification was rejected.',
              child: DialogStatusBadge(
                label: 'Unverified (Rejected)',
                icon: Icons.gpp_bad_outlined,
              ),
            );
          case VerificationStatusEnum.pending:
            return const Tooltip(
              message: 'This reporter\'s account has not been verified yet.',
              child: DialogStatusBadge(
                label: 'Unverified',
                icon: Icons.help_outline,
              ),
            );
        }
      },
    );
  }

  Widget _guest() => const Tooltip(
        message: 'This report was not sent from an app account.',
        child: DialogStatusBadge(
          label: 'No Account (Guest)',
          icon: Icons.person_off_outlined,
        ),
      );
}
