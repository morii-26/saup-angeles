import 'package:flutter/material.dart';
import '/services/clock/app_clock.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/models/admin/citizen_user_model.dart';
import '/providers/admin/admin_notification_provider.dart';
import '/utils/admin/date_format.dart';
import '/utils/app_colors.dart';
import '/utils/relative_time.dart';

/// The Super Admin's bell in the dashboard header, beside the profile chip.
///
/// It lists two kinds of alert, each with a "Review" button that opens that
/// account's review dialog directly:
///  * accounts unverified for 3 days or longer (the scheduled
///    unverified_account_alerts Cloud Function writes one per account). They
///    disappear by themselves once the account is approved or rejected;
///  * citizens who edited their profile in the last 7 days (the
///    notifyProfileEdited Cloud Function). They count in the badge until the
///    bell has been opened and closed once.
///
/// The badge adds the two counts.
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
    final unverified = ref.watch(
      unverifiedAccountAlertsProvider.select((alerts) => alerts.length),
    );
    final unreadEdits = ref.watch(unreadProfileEditCountProvider);
    final count = unverified + unreadEdits;

    return MenuAnchor(
      controller: _menu,
      // The profile updates were on screen: stop counting them.
      onClose: () => ref.read(profileEditsSeenAtProvider.notifier).markAllSeen(),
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
              ? 'No new notifications'
              : '$count notification${count == 1 ? '' : 's'}',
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
    final edits = ref.watch(profileEditAlertsProvider);
    final seenAt = ref.watch(profileEditsSeenAtProvider);

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Padding(
          padding: EdgeInsets.fromLTRB(16, 14, 16, 12),
          child: Text(
            'Notifications',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: AppColors.text1,
            ),
          ),
        ),
        const Divider(height: 1, color: AppColors.border),
        if (alerts.isEmpty && edits.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 32, horizontal: 16),
            child: Column(
              children: [
                Icon(Icons.check_circle_outline,
                    size: 30, color: AppColors.text3),
                SizedBox(height: 8),
                Text(
                  'Nothing needs your attention.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 13, color: AppColors.text2),
                ),
              ],
            ),
          )
        else
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 440),
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (alerts.isNotEmpty) ...[
                    const _SectionLabel('Needs action'),
                    for (var i = 0; i < alerts.length; i++) ...[
                      if (i > 0)
                        const Divider(height: 1, color: AppColors.border),
                      _AlertTile(
                        alert: alerts[i],
                        onReview: () => onReview(alerts[i].user),
                      ),
                    ],
                  ],
                  if (edits.isNotEmpty) ...[
                    if (alerts.isNotEmpty)
                      const Divider(height: 1, color: AppColors.border),
                    const _SectionLabel('Profile updates'),
                    for (var i = 0; i < edits.length; i++) ...[
                      if (i > 0)
                        const Divider(height: 1, color: AppColors.border),
                      _ProfileEditTile(
                        item: edits[i],
                        unread: (edits[i].alert.createdAt
                                    ?.millisecondsSinceEpoch ??
                                0) >
                            seenAt,
                        onReview: () => onReview(edits[i].user),
                      ),
                    ],
                  ],
                ],
              ),
            ),
          ),
      ],
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      child: Text(
        text.toUpperCase(),
        style: const TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.6,
          color: AppColors.text3,
        ),
      ),
    );
  }
}

/// "Maria Cruz updated their profile (name and address)." with how long ago
/// it happened and a Review button. A dot marks the ones not seen yet.
class _ProfileEditTile extends StatelessWidget {
  const _ProfileEditTile({
    required this.item,
    required this.unread,
    required this.onReview,
  });

  final ProfileEditAlert item;
  final bool unread;
  final VoidCallback onReview;

  static const _teal = Color(0xFF00695C);

  @override
  Widget build(BuildContext context) {
    final at = item.alert.createdAt;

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
              color: _teal.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(8),
            ),
            child: const Icon(
              Icons.manage_accounts_outlined,
              size: 17,
              color: _teal,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.alert.message,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: unread ? FontWeight.w700 : FontWeight.w500,
                    color: AppColors.text1,
                  ),
                ),
                if (at != null) ...[
                  const SizedBox(height: 3),
                  Text(
                    updatedAgoLabel(at, AppClock.now()),
                    style: const TextStyle(
                      fontSize: 11.5,
                      color: AppColors.text2,
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (unread)
            const Padding(
              padding: EdgeInsets.only(top: 6, right: 4),
              child: Icon(Icons.circle, size: 8, color: AppColors.error),
            ),
          const SizedBox(width: 4),
          TextButton(onPressed: onReview, child: const Text('Review')),
        ],
      ),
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
