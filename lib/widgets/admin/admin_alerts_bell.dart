import 'package:flutter/material.dart';
import '/services/clock/app_clock.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/models/admin/citizen_user_model.dart';
import '/providers/admin/admin_notification_provider.dart';
import '/utils/admin/date_format.dart';
import '/utils/app_colors.dart';

/// The Super Admin's bell in the dashboard header, beside the profile chip.
///
/// It lists the accounts that have been unverified for 3 days or longer (the
/// scheduled unverified_account_alerts Cloud Function writes one alert per
/// account). Each entry has a "Review" button that opens that account's
/// review dialog directly. Entries disappear by themselves once the account
/// is approved or rejected, and the badge counts what is left.
class AdminAlertsBell extends ConsumerStatefulWidget {
  const AdminAlertsBell({super.key, required this.onReview});

  /// Called with the account to review; the dashboard switches to the User
  /// Verification tab and opens the review dialog for it.
  final void Function(CitizenUser user) onReview;

  @override
  ConsumerState<AdminAlertsBell> createState() => _AdminAlertsBellState();
}

class _AdminAlertsBellState extends ConsumerState<AdminAlertsBell> {
  final _menu = MenuController();

  static const _popoverWidth = 400.0;

  void _review(CitizenUser user) {
    _menu.close();
    widget.onReview(user);
  }

  @override
  Widget build(BuildContext context) {
    final count = ref.watch(
      unverifiedAccountAlertsProvider.select((alerts) => alerts.length),
    );

    return MenuAnchor(
      controller: _menu,
      alignmentOffset: const Offset(-(_popoverWidth - 40), 8),
      style: MenuStyle(
        backgroundColor: const WidgetStatePropertyAll(Colors.white),
        surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
        elevation: const WidgetStatePropertyAll(10),
        padding: const WidgetStatePropertyAll(EdgeInsets.zero),
        shape: WidgetStatePropertyAll(
          RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: const BorderSide(color: AppColors.border),
          ),
        ),
      ),
      menuChildren: [
        SizedBox(
          width: _popoverWidth,
          child: _Popover(onReview: _review),
        ),
      ],
      builder: (context, controller, _) {
        return Tooltip(
          message: count == 0
              ? 'No accounts need action'
              : '$count unverified account${count == 1 ? '' : 's'} need action',
          child: Material(
            color: Colors.white,
            shape: const CircleBorder(side: BorderSide(color: AppColors.border)),
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: () =>
                  controller.isOpen ? controller.close() : controller.open(),
              child: SizedBox(
                width: 40,
                height: 40,
                child: Center(
                  child: Badge(
                    isLabelVisible: count > 0,
                    backgroundColor: AppColors.error,
                    label: Text(
                      count > 99 ? '99+' : '$count',
                      style: const TextStyle(fontSize: 10, color: Colors.white),
                    ),
                    child: const Icon(
                      Icons.notifications_outlined,
                      size: 21,
                      color: AppColors.text1,
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _Popover extends ConsumerWidget {
  const _Popover({required this.onReview});

  final void Function(CitizenUser user) onReview;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final alerts = ref.watch(unverifiedAccountAlertsProvider);

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Padding(
          padding: EdgeInsets.fromLTRB(16, 14, 16, 12),
          child: Text(
            'Needs action',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: AppColors.text1,
            ),
          ),
        ),
        const Divider(height: 1, color: AppColors.border),
        if (alerts.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 32, horizontal: 16),
            child: Column(
              children: [
                Icon(Icons.check_circle_outline,
                    size: 30, color: AppColors.text3),
                SizedBox(height: 8),
                Text(
                  'No account has been unverified for 3 days.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 13, color: AppColors.text2),
                ),
              ],
            ),
          )
        else
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 400),
            child: SingleChildScrollView(
              child: Column(
                children: [
                  for (var i = 0; i < alerts.length; i++) ...[
                    if (i > 0)
                      const Divider(height: 1, color: AppColors.border),
                    _AlertTile(
                      alert: alerts[i],
                      onReview: () => onReview(alerts[i].user),
                    ),
                  ],
                ],
              ),
            ),
          ),
      ],
    );
  }
}

class _AlertTile extends StatelessWidget {
  const _AlertTile({required this.alert, required this.onReview});

  final UnverifiedAccountAlert alert;
  final VoidCallback onReview;

  @override
  Widget build(BuildContext context) {
    // The account's real age today (the alert's own number is from the day it
    // was written), falling back to the alert's when the date is unknown.
    final created = alert.user.createdAt;
    final days = created == null
        ? alert.alert.daysUnverified
        : AppClock.now().difference(created).inDays;
    final name = alert.user.fullName.isEmpty
        ? alert.alert.userName
        : alert.user.fullName;

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 32,
            height: 32,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: AppColors.error.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(8),
            ),
            child: const Icon(
              Icons.hourglass_bottom,
              size: 17,
              color: AppColors.error,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Account $name has been unverified for $days '
                  '${days == 1 ? 'day' : 'days'}. Action required.',
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: AppColors.text1,
                  ),
                ),
                if (created != null) ...[
                  const SizedBox(height: 3),
                  Text(
                    'Registered ${formatDate(created)}',
                    style: const TextStyle(fontSize: 11.5, color: AppColors.text2),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 8),
          TextButton(onPressed: onReview, child: const Text('Review')),
        ],
      ),
    );
  }
}
