import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/models/admin/admin_notification.dart';
import '/providers/admin/admin_notification_provider.dart';
import '/services/clock/app_clock.dart';
import '/utils/admin/admin_notification_style.dart';
import '/utils/app_colors.dart';
import '/utils/notification_time_format.dart';
import '/widgets/common/dialog_kit.dart';

/// The Super Admin's notification bell in the dashboard header, beside the
/// profile chip. It behaves like the Dispatcher's bell (NotificationBell):
///
///  * shows the unread count and a live list of notifications (newest first)
///    with an unread dot and a timestamp on every row;
///  * clicking a notification marks it read and calls [onOpen];
///  * each row has a remove (X) button, with a confirmation;
///  * "Mark all as read" clears every unread dot at once, and "Clear all"
///    empties the list. Opening the bell on its own does NOT mark anything
///    read.
///
/// What is read or cleared is remembered per Super Admin on this browser (see
/// adminNotificationMarksProvider): admin_notifications is write-protected.
class AdminAlertsBell extends ConsumerStatefulWidget {
  const AdminAlertsBell({super.key, required this.onOpen, this.onDark = false});

  /// Called with the notification that was clicked; the dashboard switches to
  /// the User Verification tab and, when the alert is about one account,
  /// opens that account's review dialog.
  final void Function(AdminBellItem item) onOpen;

  /// True on the dark header of the Super Admin dashboard.
  final bool onDark;

  @override
  ConsumerState<AdminAlertsBell> createState() => _AdminAlertsBellState();
}

class _AdminAlertsBellState extends ConsumerState<AdminAlertsBell> {
  final _menu = MenuController();

  static const _popoverWidth = 400.0;

  // ─── Open ───────────────────────────────────────────────────────────────

  /// Marks [item] read and hands it to the dashboard. The menu closes first:
  /// its rows are disposed with it.
  void _open(AdminBellItem item) {
    _menu.close();

    ref.read(adminNotificationMarksProvider.notifier).markRead(item.id);
    widget.onOpen(item);
  }

  // ─── Remove / clear ─────────────────────────────────────────────────────

  Future<void> _confirmAndRemove(AdminBellItem item) async {
    // The confirmation is a dialog, which would close the menu anyway.
    _menu.close();

    final confirmed = await showConfirmDialog(
      context,
      title: 'Remove Notification',
      message: 'Remove this notification from your list? It is only removed '
          'for you, on this browser.',
      confirmLabel: 'Yes, Remove It',
      cancelLabel: 'No, Keep It',
      tone: DialogTone.danger,
    );

    if (!confirmed || !mounted) return;

    ref.read(adminNotificationMarksProvider.notifier).dismiss(item.id);
  }

  Future<void> _confirmAndClearAll() async {
    _menu.close();

    final ids = [for (final i in ref.read(adminBellItemsProvider)) i.id];
    if (ids.isEmpty) return;

    final confirmed = await showConfirmDialog(
      context,
      title: 'Clear All Notifications',
      message: 'Remove all ${ids.length} notifications from your list? They '
          'are only removed for you, on this browser. Accounts waiting for '
          'verification stay in the User Verification tab.',
      confirmLabel: 'Yes, Clear All',
      cancelLabel: 'No, Keep Them',
      tone: DialogTone.danger,
    );

    if (!confirmed || !mounted) return;

    ref.read(adminNotificationMarksProvider.notifier).dismissAll(ids);
  }

  void _markAllRead() {
    final ids = [for (final i in ref.read(adminBellItemsProvider)) i.id];

    ref.read(adminNotificationMarksProvider.notifier).markAllRead(ids);
  }

  @override
  Widget build(BuildContext context) {
    final unread = ref.watch(adminUnreadCountProvider);

    return MenuAnchor(
      controller: _menu,
      // Right edges line up: the bell sits at the far right of the header.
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
          child: _Popover(
            onOpen: _open,
            onRemove: _confirmAndRemove,
            onMarkAllRead: _markAllRead,
            onClearAll: _confirmAndClearAll,
          ),
        ),
      ],
      builder: (context, controller, _) {
        return Tooltip(
          message:
              unread == 0 ? 'Notifications' : 'Notifications ($unread unread)',
          child: Material(
            color: widget.onDark ? const Color(0xE60A0F1D) : Colors.white,
            shape: CircleBorder(
              side: BorderSide(
                color: widget.onDark ? const Color(0xFF232A3B) : AppColors.border,
              ),
            ),
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: () =>
                  controller.isOpen ? controller.close() : controller.open(),
              child: SizedBox(
                width: 40,
                height: 40,
                child: Center(
                  child: Badge(
                    isLabelVisible: unread > 0,
                    backgroundColor: AppColors.error,
                    label: Text(
                      unread > 99 ? '99+' : '$unread',
                      style: const TextStyle(fontSize: 10, color: Colors.white),
                    ),
                    child: Icon(
                      Icons.notifications_outlined,
                      size: 21,
                      color:
                          widget.onDark ? const Color(0xFFF2F2F2) : AppColors.text1,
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
  const _Popover({
    required this.onOpen,
    required this.onRemove,
    required this.onMarkAllRead,
    required this.onClearAll,
  });

  final ValueChanged<AdminBellItem> onOpen;
  final ValueChanged<AdminBellItem> onRemove;
  final VoidCallback onMarkAllRead;
  final VoidCallback onClearAll;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final items = ref.watch(adminBellItemsProvider);
    final unread = ref.watch(adminUnreadCountProvider);

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 8, 10),
          child: Row(
            children: [
              const Text(
                'Notifications',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: AppColors.text1,
                ),
              ),
              const SizedBox(width: 8),
              if (unread > 0)
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  decoration: BoxDecoration(
                    color: AppColors.brandWith(0.1),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    '$unread new',
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: AppColors.brand,
                    ),
                  ),
                ),
              const Spacer(),
              if (unread > 0)
                TextButton(
                  onPressed: onMarkAllRead,
                  style: _linkStyle,
                  child: const Text('Mark all as read'),
                ),
            ],
          ),
        ),
        const Divider(height: 1, color: AppColors.border),
        if (items.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 32, horizontal: 16),
            child: Column(
              children: [
                Icon(Icons.notifications_none_rounded,
                    size: 30, color: AppColors.text3),
                SizedBox(height: 8),
                Text(
                  'No notifications',
                  style: TextStyle(fontSize: 13, color: AppColors.text2),
                ),
                SizedBox(height: 4),
                Text(
                  'Account verification and profile updates will appear here.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 12, color: AppColors.text3),
                ),
              ],
            ),
          )
        else ...[
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 420),
            child: SingleChildScrollView(
              child: Column(
                children: [
                  for (var i = 0; i < items.length; i++) ...[
                    if (i > 0)
                      const Divider(height: 1, color: AppColors.border),
                    _PopoverItem(
                      item: items[i],
                      onOpen: () => onOpen(items[i]),
                      onRemove: () => onRemove(items[i]),
                    ),
                  ],
                ],
              ),
            ),
          ),
          const Divider(height: 1, color: AppColors.border),
          Align(
            alignment: Alignment.centerRight,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(8, 4, 8, 4),
              child: TextButton(
                onPressed: onClearAll,
                style: _linkStyle,
                child: const Text('Clear all'),
              ),
            ),
          ),
        ],
      ],
    );
  }

  static final _linkStyle = TextButton.styleFrom(
    foregroundColor: AppColors.brand,
    padding: const EdgeInsets.symmetric(horizontal: 8),
    minimumSize: const Size(0, 32),
    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    textStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
  );
}

class _PopoverItem extends StatelessWidget {
  const _PopoverItem({
    required this.item,
    required this.onOpen,
    required this.onRemove,
  });

  final AdminBellItem item;
  final VoidCallback onOpen;
  final VoidCallback onRemove;

  /// The sentence shown for the alert. "Unverified for 3 days" is worded from
  /// the account's real age today (the alert's own number is from the day it
  /// was written), falling back to the alert's when the date is unknown.
  String get _message {
    final alert = item.notification;
    if (alert.alertType != VerificationAlertType.unverifiedThreeDays) {
      return alert.message;
    }

    final created = item.user?.createdAt;
    final days = created == null
        ? alert.daysUnverified
        : AppClock.now().difference(created).inDays;
    final fullName = item.user?.fullName ?? '';
    final name = fullName.isEmpty ? alert.userName : fullName;

    return 'Account $name has been unverified for $days '
        '${days == 1 ? 'day' : 'days'}. Action required.';
  }

  @override
  Widget build(BuildContext context) {
    final style = adminNotificationStyleFor(item.notification);
    final at = item.notification.createdAt;
    final unread = !item.isRead;

    return Ink(
      color: unread ? style.color.withValues(alpha: 0.05) : null,
      child: InkWell(
        onTap: onOpen,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 11, 8, 11),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 32,
                height: 32,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: style.color.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(style.icon, size: 17, color: style.color),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            style.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight:
                                  unread ? FontWeight.w700 : FontWeight.w600,
                              color: style.color,
                            ),
                          ),
                        ),
                        if (unread)
                          Container(
                            margin: const EdgeInsets.only(left: 8),
                            width: 8,
                            height: 8,
                            decoration: BoxDecoration(
                              color: style.color,
                              shape: BoxShape.circle,
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      _message,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 12,
                        height: 1.35,
                        color: AppColors.text1,
                      ),
                    ),
                    if (at != null) ...[
                      const SizedBox(height: 3),
                      Text(
                        formatNotificationTimestamp(at),
                        style: const TextStyle(
                          fontSize: 11,
                          color: AppColors.text2,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 4),
              InkWell(
                onTap: onRemove,
                borderRadius: BorderRadius.circular(12),
                child: const Tooltip(
                  message: 'Remove notification',
                  child: Padding(
                    padding: EdgeInsets.all(4),
                    child: Icon(
                      Icons.close_rounded,
                      size: 18,
                      color: AppColors.text2,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
