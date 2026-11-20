import 'package:flutter/material.dart';
import '/providers/clock_provider.dart';
import '/widgets/common/clock_chip.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/models/admin/admin_notification.dart';
import '/models/backup/backup_audience.dart';
import '/providers/auth_provider.dart';
import '/providers/admin/admin_notification_provider.dart';
import '/providers/admin/global_map_provider.dart';
import '/providers/admin/prank_appeal_provider.dart';
import '/providers/admin/super_admin_navigation_provider.dart';
import '/providers/admin/user_verification_provider.dart';
import '/utils/admin/verification_arrival_snackbar.dart';
import '/utils/super_admin_tabs.dart';
import '/widgets/admin/admin_alerts_bell.dart';
import '/widgets/admin/user_review_dialog.dart';
import '/widgets/common/dashboard_shell.dart';
import '/widgets/common/session_chip.dart';
import '../backup/backup_restore_view.dart';
import 'audit_logs_view.dart';
import 'dispatcher_accounts_view.dart';
import 'emergency_services_view.dart';
import 'global_map_view.dart';
import 'global_reports_view.dart';
import 'guardian_consent_view.dart';
import 'prank_appeals_view.dart';
import 'super_admin_overview_view.dart';
import 'super_admin_profile_view.dart';
import 'user_verification_view.dart';

/// Super Admin dashboard. It uses the same [DashboardShell] (sidebar, header,
/// content frame) as the dispatcher's DashboardPage; only the nav items and
/// views differ. Order must match [SuperAdminTabs].
class SuperAdminDashboardPage extends ConsumerWidget {
  const SuperAdminDashboardPage({super.key});

  static const _items = [
    DashboardNavItem(
      icon: Icons.grid_view_rounded,
      label: 'Dashboard',
      pageTitle: 'Super Admin Dashboard',
      pageSubtitle: 'System-wide oversight and administration',
    ),
    DashboardNavItem(
      icon: Icons.badge_outlined,
      label: 'Dispatchers',
      pageTitle: 'Dispatchers',
      pageSubtitle: 'Create and manage dispatcher accounts',
    ),
    DashboardNavItem(
      icon: Icons.local_hospital_outlined,
      label: 'Emergency Services',
      pageTitle: 'Emergency Services',
      pageSubtitle: 'Manage stations and their map locations',
    ),
    DashboardNavItem(
      icon: Icons.verified_user_outlined,
      label: 'User Verification',
      pageTitle: 'User Verification',
      pageSubtitle: 'Review citizen accounts and their documents',
    ),
    DashboardNavItem(
      icon: Icons.family_restroom_outlined,
      label: 'Guardian Consent',
      pageTitle: 'Guardian Consent',
      pageSubtitle: 'Monitor parental consent for minor accounts',
    ),
    DashboardNavItem(
      icon: Icons.gpp_maybe_outlined,
      label: 'Prank Appeals',
      pageTitle: 'Prank Appeals',
      pageSubtitle: 'Accounts locked for prank reports',
    ),
    DashboardNavItem(
      icon: Icons.description_outlined,
      label: 'All Reports',
      pageTitle: 'All Reports',
      pageSubtitle: 'Reports across Police, Fire and Medical',
    ),
    DashboardNavItem(
      icon: Icons.map_outlined,
      label: 'Global Map',
      pageTitle: 'Global Map',
      pageSubtitle: 'Live incidents from every department',
    ),
    DashboardNavItem(
      icon: Icons.fact_check_outlined,
      label: 'Audit Logs',
      pageTitle: 'Audit Logs',
      pageSubtitle: 'Who did what, from the web and mobile apps',
    ),
    DashboardNavItem(
      icon: Icons.settings_backup_restore,
      label: 'Backup & Restore',
      pageTitle: 'Backup & Restore',
      pageSubtitle: 'Save and restore reports and audit logs',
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
    final admin = ref.watch(authProvider.select((s) => s.admin));
    final selected = ref.watch(superAdminNavigationProvider);
    final nav = ref.read(superAdminNavigationProvider.notifier);

    // Accounts waiting for a decision, shown as a badge on the User
    // Verification tab. Watching it here also keeps the users stream running
    // while the Super Admin is on any other tab, so the badge is always live.
    final pendingVerifications = ref.watch(pendingVerificationCountProvider);
    final lockedForPranks = ref.watch(prankLockedCountProvider);

    // Real-time arrivals: the notifyVerificationArrival Cloud Function writes
    // an admin_notifications document when a citizen finishes setting up or
    // resubmits. Show it the moment it lands.
    ref.listen<AsyncValue<AdminNotification>>(adminArrivalProvider, (_, next) {
      final arrival = next.value;
      if (arrival == null || !context.mounted) return;

      showVerificationArrival(
        context,
        arrival,
        onReview: () {
          nav.select(SuperAdminTabs.userVerification);

          // A profile edit is about one account: open it directly.
          if (arrival.alertType != VerificationAlertType.profileEdit) return;

          final users = ref.read(citizenUsersProvider).value ?? const [];
          for (final user in users) {
            if (user.uid == arrival.userId) {
              showUserReviewDialog(context, user);
              return;
            }
          }
        },
      );
    });

    // From the All Reports table: open the Global Map on that report.
    void showOnMap(String reportId) {
      ref.read(globalMapProvider.notifier).showReport(reportId);
      nav.select(SuperAdminTabs.globalMap);
    }

    return DashboardShell(
      items: _items,
      selectedIndex: selected,
      onSelect: nav.select,
      dividersBefore: const {SuperAdminTabs.allReports, SuperAdminTabs.profile},
      badgeCounts: {
        SuperAdminTabs.userVerification: pendingVerifications,
        SuperAdminTabs.prankAppeals: lockedForPranks,
      },
      // Top right of the header: accounts unverified for 3+ days (the bell),
      // then the profile chip.
      headerTrailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const ClockChip(canEdit: true, onDark: true),
          const SizedBox(width: 10),
          AdminAlertsBell(
            onReview: (user) {
              nav.select(SuperAdminTabs.userVerification);
              showUserReviewDialog(context, user);
            },
          ),
          const SizedBox(width: 14),
          SessionChip(
            onDark: true,
            name: admin?.fullName ?? 'Super Admin',
            roleLabel: 'Super Admin',
            onTap: () => nav.select(SuperAdminTabs.profile),
          ),
        ],
      ),
      child: KeyedSubtree(
        // New key when the app clock changes: the open tab rebuilds with the
        // new time (its filters reset).
        key: ValueKey(ref.watch(clockRevisionProvider)),
        child: switch (selected) {
        SuperAdminTabs.overview => const SuperAdminOverviewView(),
        SuperAdminTabs.dispatchers => const DispatcherAccountsView(),
        SuperAdminTabs.emergencyServices => const EmergencyServicesView(),
        SuperAdminTabs.userVerification => const UserVerificationView(),
        SuperAdminTabs.guardianConsent => const GuardianConsentView(),
        SuperAdminTabs.prankAppeals => const PrankAppealsView(),
        SuperAdminTabs.allReports => GlobalReportsView(onShowOnMap: showOnMap),
        SuperAdminTabs.globalMap => const GlobalMapView(),
        SuperAdminTabs.auditLogs => const AuditLogsView(),
        SuperAdminTabs.backup => const BackupRestoreView(
            audience: BackupAudience.superAdmin(),
          ),
        SuperAdminTabs.profile => const SuperAdminProfileView(),
        _ => const SuperAdminOverviewView(),
      }),
    );
  }
}
