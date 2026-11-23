import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/models/notification_alert_model.dart';
import '/models/report_model.dart';
import '/providers/dashboard_navigation_provider.dart';
import '/providers/notification_providers.dart';
import '/providers/selected_incident_provider.dart';
import '/utils/app_colors.dart';
import '/utils/dashboard_tabs.dart';
import '/utils/notification_style.dart';
import '/utils/notification_time_format.dart';
import '/utils/snackbar_helper.dart';
import '/viewmodels/reports_viewmodel.dart';
import '/widgets/common/dialog_kit.dart';

class NotificationsView extends ConsumerWidget {
  const NotificationsView({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final history = ref.watch(
      notificationCenterProvider.select((s) => s.history),
    );

    if (history.isEmpty) {
      return const _PlaceholderView(
        icon: Icons.notifications_outlined,
        title: 'Notifications',
        description:
            'System alerts, dispatch updates, and\nnotifications will appear here.',
        badge: 'Live',
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.all(24),
      itemCount: history.length,
      separatorBuilder: (_, __) => const SizedBox(height: 10),
      itemBuilder: (context, index) => _NotificationTile(alert: history[index]),
    );
  }
}

class _NotificationTile extends ConsumerWidget {
  const _NotificationTile({required this.alert});

  final NotificationAlertModel alert;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final style = notificationStyleFor(alert);
    final showResponder = (alert.type == NotificationEventType.dispatched ||
            alert.type == NotificationEventType.onScene) &&
        alert.assignedResponderName.isNotEmpty;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: alert.isRead ? AppColors.border : style.color.withOpacity(0.35),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 38,
            height: 38,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: style.color.withOpacity(0.1),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(style.icon, color: style.color, size: 19),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        style.label,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: style.color,
                        ),
                      ),
                    ),
                    Text(
                      formatNotificationTimestamp(alert.occurredAt),
                      style: const TextStyle(fontSize: 11, color: AppColors.text2),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  alert.message,
                  style: const TextStyle(fontSize: 12.5, color: AppColors.text1, height: 1.4),
                ),
                if (showResponder) ...[
                  const SizedBox(height: 4),
                  Text(
                    'Responder: ${alert.assignedResponderName}',
                    style: const TextStyle(fontSize: 11, color: AppColors.text2),
                  ),
                ],
                if (alert.referenceNumber.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    'Ref: ${alert.referenceNumber}',
                    style: const TextStyle(fontSize: 11, color: AppColors.text2),
                  ),
                ],
                const SizedBox(height: 10),
                _buildNavButton(context, ref, style.color),
              ],
            ),
          ),
          if (!alert.isRead)
            Container(
              margin: const EdgeInsets.only(left: 8, top: 4),
              width: 8,
              height: 8,
              decoration: BoxDecoration(
                color: style.color,
                shape: BoxShape.circle,
              ),
            ),
          const SizedBox(width: 4),
          InkWell(
            onTap: () => _confirmAndRemove(context, ref),
            borderRadius: BorderRadius.circular(12),
            child: const Tooltip(
              message: 'Remove notification',
              child: Padding(
                padding: EdgeInsets.all(2),
                child: Icon(Icons.close_rounded, size: 18, color: AppColors.text2),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ─── Remove ─────────────────────────────────────────────────────────────

  Future<void> _confirmAndRemove(BuildContext context, WidgetRef ref) async {
    final confirmed = await showConfirmDialog(
      context,
      title: 'Remove Notification',
      message: 'Are you sure you want to remove this notification? You will '
          'not be able to see it again.',
      confirmLabel: 'Yes, Remove It',
      cancelLabel: 'No, Keep It',
      tone: DialogTone.danger,
    );

    if (!confirmed) return;

    final removed = await ref
        .read(notificationCenterProvider.notifier)
        .removeNotification(alert.id);

    if (!removed && context.mounted) {
      SnackbarHelper.showError(
        context,
        'Could not remove the notification. Please try again.',
      );
    }
  }

  // ─── Navigation ─────────────────────────────────────────────────────────

  /// newReport / dispatched / onScene -> Live Incidents.
  /// resolved / cancelled -> Reports (a closed report leaves Live Incidents).
  bool get _opensLiveIncidents =>
      alert.type != NotificationEventType.resolved &&
      alert.type != NotificationEventType.cancelled;

  Widget _buildNavButton(BuildContext context, WidgetRef ref, Color color) {
    final live = _opensLiveIncidents;

    return OutlinedButton.icon(
      onPressed: () => live ? _goToLiveIncident(ref) : _goToReports(ref),
      icon: Icon(
        live ? Icons.sensors_rounded : Icons.description_outlined,
        size: 15,
      ),
      label: Text(live ? 'Go to Live Incident' : 'Go to Reports'),
      style: OutlinedButton.styleFrom(
        foregroundColor: color,
        side: BorderSide(color: color.withOpacity(0.5)),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        minimumSize: Size.zero,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        textStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
      ),
    );
  }

  Future<void> _goToLiveIncident(WidgetRef ref) async {
    // Grab everything we need from `ref` up front, because the Firestore
    // fallback below is async.
    final navigation = ref.read(dashboardNavigationProvider.notifier);
    final selection = ref.read(selectedIncidentProvider.notifier);
    final repository = ref.read(reportRepositoryProvider);

    // Usually the report is already in memory (the dashboard home tab
    // starts the reports stream); otherwise fetch it once.
    ReportModel? report = ref.read(reportByIdProvider(alert.reportId));
    if (report == null && repository != null) {
      try {
        report = await repository.getReportById(alert.reportId);
      } catch (e) {
        debugPrint('Could not load report ${alert.reportId}: $e');
      }
    }

    // Select first so the Live Incidents table/map already know which
    // incident to highlight when they build. If the report can't be found
    // (e.g. it was deleted) we still switch tabs.
    if (report != null) selection.focus(report);
    navigation.select(DashboardTabs.liveIncidents);
  }

  void _goToReports(WidgetRef ref) {
    ref.read(dashboardNavigationProvider.notifier).select(DashboardTabs.reports);
  }
}

class _PlaceholderView extends StatelessWidget {
  final IconData icon;
  final String title;
  final String description;
  final String? badge;

  const _PlaceholderView({
    required this.icon,
    required this.title,
    required this.description,
    this.badge,
  });

  @override
  Widget build(BuildContext context) {
    // Top-aligned with a little breathing room, never vertically centered.
    return Align(
      alignment: Alignment.topCenter,
      child: Padding(
        padding: const EdgeInsets.only(top: 72),
        child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 68,
            height: 68,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: AppColors.brandWith(0.08),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppColors.brandWith(0.15)),
            ),
            child: Icon(icon, size: 32, color: AppColors.brand),
          ),
          const SizedBox(height: 20),
          if (badge != null) ...[
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: AppColors.brandWith(0.08),
                borderRadius: BorderRadius.circular(20),
              ),
              child: Text(
                badge!,
                style: const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: AppColors.brand,
                  letterSpacing: 0.4,
                ),
              ),
            ),
            const SizedBox(height: 12),
          ],
          Text(
            title,
            style: const TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w700,
              color: AppColors.text1,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            description,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 13,
              color: AppColors.text2,
              height: 1.6,
            ),
          ),
        ],
      ),
      ),
    );
  }
}