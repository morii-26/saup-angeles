import 'package:flutter/material.dart';
import '/providers/clock_provider.dart';
import '/widgets/common/clock_chip.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/models/backup/backup_audience.dart';
import '/utils/dashboard_tabs.dart';
import '/providers/auth_provider.dart';
import '/providers/dashboard_navigation_provider.dart';
import '/providers/dashboard_home_providers.dart';
import '/providers/prank_cases_provider.dart';
import '/widgets/common/dashboard_shell.dart' show DashboardNavItem;
import '/widgets/common/glass_dashboard_shell.dart';
import '/widgets/common/notification_bell.dart';
import '/widgets/common/notification_overlay.dart';
import '/widgets/reports/sms_draft_dock.dart';
import '/widgets/common/session_chip.dart';
import '/utils/admin/department_style.dart';
import '/utils/app_colors.dart';
import '/utils/dashboard_chrome.dart';

import 'dashboard/dashboard_home_view.dart';
import 'dashboard/live_incidents_view.dart';
import 'dashboard/dispatch_view.dart';
import 'dashboard/schedule_view.dart';
import 'dashboard/reports_view.dart';
import 'dashboard/pranks_view.dart';
import '../backup/backup_restore_view.dart';
import 'dashboard/profile_view.dart';

/// Dispatcher dashboard. The sidebar, header and content frame come from the
/// [GlassDashboardShell] (the Super Admin keeps the original shell). The
/// selected tab lives in [dashboardNavigationProvider] so other views (e.g.
/// the home tab's "View All") can switch tabs.
class DashboardPage extends ConsumerWidget {
  const DashboardPage({super.key});

  static const _items = [
    DashboardNavItem(
      icon: Icons.grid_view_rounded,
      label: 'Dashboard',
      pageTitle: 'Emergency Response Dashboard',
      pageSubtitle: 'Dispatch & Coordination Center',
    ),
    DashboardNavItem(
      icon: Icons.monitor_heart_outlined,
      label: 'Live Incidents',
      pageTitle: 'Live Incidents',
      pageSubtitle: 'Real-time monitoring of active emergencies',
    ),
    DashboardNavItem(
      icon: Icons.local_shipping_outlined,
      label: 'Responders',
      pageTitle: 'Responders',
      pageSubtitle: 'Create, Edit, Activate and Deactivate Responders',
    ),
    DashboardNavItem(
      icon: Icons.calendar_month_outlined,
      label: 'Schedule',
      pageTitle: 'Duty Schedule',
      pageSubtitle: 'Weekly shifts, leave and swaps for your responders',
    ),
    DashboardNavItem(
      icon: Icons.description_outlined,
      label: 'Reports',
      pageTitle: 'Reports & Analytics',
      pageSubtitle: 'Incident history',
    ),
    DashboardNavItem(
      icon: Icons.flag_outlined,
      label: 'Pranks',
      pageTitle: 'Prank Reports',
      pageSubtitle: 'Flagged reports and their senders\' other pending reports',
    ),
    DashboardNavItem(
      icon: Icons.settings_backup_restore,
      label: 'Backup & Restore',
      pageTitle: 'Backup & Restore',
      pageSubtitle: 'Save and restore your station\'s reports',
    ),
    DashboardNavItem(
      icon: Icons.person_outlined,
      label: 'Profile',
      pageTitle: 'Profile',
      pageSubtitle: 'Account preferences and details',
    ),
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(currentDispatcherProvider);
    final selected = ref.watch(dashboardNavigationProvider);
    final activeReports = ref.watch(
      activeReportsSummaryProvider.select((s) => s.active),
    );

    final prankCount = ref.watch(prankFlaggedCountProvider);

    return GlassDashboardShell(
      items: _items,
      // Sidebar and top bar take the dispatcher's department shade.
      chromeColor: user?.department.chromeColor ?? AppColors.chrome,
      selectedIndex: selected,
      dividersBefore: const {DashboardTabs.reports},
      sectionLabels: const {
        DashboardTabs.home: 'Operations',
        DashboardTabs.reports: 'Administration',
      },
      // Open (unresolved) reports on the Live Incidents entry.
      badgeCounts: {
        DashboardTabs.liveIncidents: activeReports,
        DashboardTabs.pranks: prankCount,
      },
      onSelect: (i) => ref.read(dashboardNavigationProvider.notifier).select(i),
      // Top right of the header: the notification bell, then the profile chip.
      headerTrailing: user == null
          ? null
          : Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const ClockChip(canEdit: true, onDark: true),
                const SizedBox(width: 10),
                const NotificationBell(onDark: true),
                const SizedBox(width: 14),
                SessionChip(
                  onDark: true,
                  name: user.fullName,
                  roleLabel: '${user.department.label} Dispatcher',
                  photoUrl: user.photoURL,
                  onTap: () => ref
                      .read(dashboardNavigationProvider.notifier)
                      .select(DashboardTabs.profile),
                ),
              ],
            ),
      overlay: const Positioned.fill(child: _DashboardOverlays()),
      child: KeyedSubtree(
        // New key when the app clock changes: the open tab rebuilds with the
        // new time (its filters reset).
        key: ValueKey(ref.watch(clockRevisionProvider)),
        child: switch (selected) {
        DashboardTabs.home => const DashboardHomeView(),
        DashboardTabs.liveIncidents => const LiveIncidentsView(),
        DashboardTabs.responders => const DispatchView(),
        DashboardTabs.schedule => const ScheduleView(),
        DashboardTabs.reports => const ReportsView(),
        DashboardTabs.pranks => const PranksView(),
        DashboardTabs.backup => BackupRestoreView(
            audience: BackupAudience.dispatcher(user?.serviceID ?? ''),
          ),
        DashboardTabs.profile => const ProfileView(),
        _ => const DashboardHomeView(),
      }),
    );
  }
}

/// Everything that floats above the dashboard: notification toasts (top
/// right) and the minimized "Log SMS Report" draft (bottom right). Both are
/// Positioned, so empty areas let clicks through to the page below.
class _DashboardOverlays extends StatelessWidget {
  const _DashboardOverlays();

  @override
  Widget build(BuildContext context) {
    return const Stack(
      children: [
        NotificationOverlayStack(),
        SmsDraftDock(),
      ],
    );
  }
}
