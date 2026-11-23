import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/enum/report_status.dart';
import '/models/notification_alert_model.dart';
import '/providers/notification_providers.dart';
import '/utils/app_colors.dart';
import '/utils/notification_style.dart';
import '/utils/notification_time_format.dart';
import '/utils/snackbar_helper.dart';
import '/viewmodels/reports_viewmodel.dart';
import '/widgets/common/dialog_kit.dart';
import '/widgets/reports/report_detail_dialog.dart';

/// The notification bell in the dashboard header, beside the profile chip.
/// It is the dispatcher's only notification screen: the old Notifications tab
/// is gone, and everything it did happens here.
///
///  * Shows the unread count and a live list of the notification log (newest
///    first) with an unread dot and a timestamp on every row.
///  * Clicking a notification marks it read and opens the Report Details
///    dialog for its report.
///  * Each row has a remove (X) button, with the same confirmation as before.
///  * "Mark all as read" clears every unread dot at once. Opening the bell on
///    its own does NOT mark anything read.
class NotificationBell extends ConsumerStatefulWidget {
  const NotificationBell({super.key, this.onDark = false});

  /// True on the dark glass header of the Dispatcher Dashboard.
  final bool onDark;

  @override
  ConsumerState<NotificationBell> createState() => _NotificationBellState();
}

class _NotificationBellState extends ConsumerState<NotificationBell> {
  final _menu = MenuController();

  static const _popoverWidth = 400.0;

  // ─── Open report ────────────────────────────────────────────────────────

  /// Marks [alert] read and opens its report. The menu closes first: its rows
  /// are disposed with it, so everything below uses the bell's own context.
  void _openReport(NotificationAlertModel alert) {
    _menu.close();

    if (!alert.isRead) {
      unawaited(ref.read(notificationCenterProvider.notifier).markRead(alert.id));
    }

    // Same options the dispatcher gets from the tab that normally lists the
    // report: Reports (view only, export, reopen) once it is resolved, Live
    // Incidents (dispatch, priority, tracking) while it is still open. The
    // dialog also checks the report's live status itself. A cancelled report
    // is closed too: nothing to dispatch or re-prioritise.
    final report = ref.read(reportByIdProvider(alert.reportId));
    final resolved = report?.status == ReportStatus.resolved;
    final closed = resolved || report?.status == ReportStatus.cancelled;

    unawaited(
      showReportDetailDialog(
        context,
        alert.reportId,
        allowDispatch: !closed,
        allowPriorityEdit: !closed,
        allowFireTypeEdit: !closed,
        allowExportPdf: resolved,
        allowTrackResponder: true,
        allowPrankFlag: true,
        allowReopen: resolved,
      ),
    );
  }

  // ─── Remove ─────────────────────────────────────────────────────────────

  Future<void> _confirmAndRemove(NotificationAlertModel alert) async {
    // The confirmation is a dialog, which would close the menu anyway.
    _menu.close();

    final confirmed = await showConfirmDialog(
      context,
      title: 'Remove Notification',
      message: 'Are you sure you want to remove this notification? You will '
          'not be able to see it again.',
      confirmLabel: 'Yes, Remove It',
      cancelLabel: 'No, Keep It',
      tone: DialogTone.danger,
    );

    if (!confirmed || !mounted) return;

    final removed = await ref
        .read(notificationCenterProvider.notifier)
        .removeNotification(alert.id);

    if (!removed && mounted) {
      SnackbarHelper.showError(
        context,
        'Could not remove the notification. Please try again.',
      );
    }
  }

  void _markAllRead() {
    unawaited(ref.read(notificationCenterProvider.notifier).clearUnread());
  }

  @override
  Widget build(BuildContext context) {
    final unread = ref.watch(
      notificationCenterProvider.select((s) => s.unreadCount),
    );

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
            onOpen: _openReport,
            onRemove: _confirmAndRemove,
            onMarkAllRead: _markAllRead,
          ),
        ),
      ],
      builder: (context, controller, _) {
        return Tooltip(
          message: unread == 0
              ? 'Notifications'
              : 'Notifications ($unread unread)',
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
                      color: widget.onDark ? const Color(0xFFF2F2F2) : AppColors.text1,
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
  });

  final ValueChanged<NotificationAlertModel> onOpen;
  final ValueChanged<NotificationAlertModel> onRemove;
  final VoidCallback onMarkAllRead;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final history = ref.watch(
      notificationCenterProvider.select((s) => s.history),
    );
    final unread = ref.watch(
      notificationCenterProvider.select((s) => s.unreadCount),
    );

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
                  style: TextButton.styleFrom(
                    foregroundColor: AppColors.brand,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    minimumSize: const Size(0, 32),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    textStyle: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  child: const Text('Mark all as read'),
                ),
            ],
          ),
        ),
        const Divider(height: 1, color: AppColors.border),
        if (history.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 32, horizontal: 16),
            child: Column(
              children: [
                Icon(Icons.notifications_none_rounded,
                    size: 30, color: AppColors.text3),
                SizedBox(height: 8),
                Text(
                  'No notifications yet',
                  style: TextStyle(fontSize: 13, color: AppColors.text2),
                ),
                SizedBox(height: 4),
                Text(
                  'New reports and dispatch updates will appear here.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 12, color: AppColors.text3),
                ),
              ],
            ),
          )
        else
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 460),
            child: SingleChildScrollView(
              child: Column(
                children: [
                  for (var i = 0; i < history.length; i++) ...[
                    if (i > 0)
                      const Divider(height: 1, color: AppColors.border),
                    _PopoverItem(
                      alert: history[i],
                      onOpen: () => onOpen(history[i]),
                      onRemove: () => onRemove(history[i]),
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

class _PopoverItem extends StatelessWidget {
  const _PopoverItem({
    required this.alert,
    required this.onOpen,
    required this.onRemove,
  });

  final NotificationAlertModel alert;
  final VoidCallback onOpen;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final style = notificationStyleFor(alert);
    final meta = [
      formatNotificationTimestamp(alert.occurredAt),
      if (alert.referenceNumber.isNotEmpty) 'Ref: ${alert.referenceNumber}',
    ].join('  ·  ');

    return Ink(
      color: alert.isRead ? null : style.color.withValues(alpha: 0.05),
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
                            style.label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: alert.isRead
                                  ? FontWeight.w600
                                  : FontWeight.w700,
                              color: style.color,
                            ),
                          ),
                        ),
                        if (!alert.isRead)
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
                      alert.message,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 12,
                        height: 1.35,
                        color: AppColors.text1,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      meta,
                      style: const TextStyle(
                        fontSize: 11,
                        color: AppColors.text2,
                      ),
                    ),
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
