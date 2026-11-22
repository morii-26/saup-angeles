import 'package:flutter/material.dart';
import '/providers/clock_provider.dart';
import '/widgets/common/clock_chip.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/models/admin/admin_notification.dart';
import '/models/admin/admin_privilege.dart';
import '/models/backup/backup_audience.dart';
import '/providers/auth_provider.dart';
import '/providers/admin/admin_access_provider.dart';
import '/providers/admin/admin_banner_provider.dart';
import '/providers/admin/admin_notification_provider.dart';
import '/providers/admin/global_map_provider.dart';
import '/providers/admin/prank_appeal_provider.dart';
import '/providers/admin/super_admin_navigation_provider.dart';
import '/providers/admin/user_verification_provider.dart';
import '/services/audio/report_update_sound.dart';
import '/utils/super_admin_tabs.dart';
import '/widgets/admin/admin_alerts_bell.dart';
import '/widgets/admin/admin_notification_banner.dart';
import '/widgets/admin/user_review_dialog.dart';
import '/widgets/common/dashboard_shell.dart';
import '/widgets/common/session_chip.dart';
import '../backup/backup_restore_view.dart';
import 'audit_logs_view.dart';
import 'admin_accounts_view.dart';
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
      icon: Icons.admin_panel_settings_outlined,
      label: 'Admin Accounts',
      pageTitle: 'Admin Accounts',
      pageSubtitle: 'Create sub-role accounts and choose what each can use',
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
      pageSubtitle: 'Suspended or banned accounts and their held reports',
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
    final access = ref.watch(adminAccessProvider);
    final nav = ref.read(superAdminNavigationProvider.notifier);

    // The open tab, or Dashboard when this account may not open it (its
    // privileges were just taken away, or it was never allowed).
    final selected = access.resolveTab(ref.watch(superAdminNavigationProvider));

    // Only the tabs this account may open, in sidebar order. Dashboard and
    // Profile are always among them. The shell works with positions in this
    // list, so every tab-keyed value below is translated to a position.
    final visible = access.visibleTabs;

    // Streams are opened only for what this account may read: the rules would
    // refuse the rest, and an account without the privilege has no use for
    // the count anyway.
    //
    // Accounts waiting for a decision, shown as a badge on the User
    // Verification tab. Watching it here also keeps the users stream running
    // while the Super Admin is on any other tab, so the badge is always live.
    final canVerify = access.can(AdminPrivilege.verifyUsers);
    final pendingVerifications =
        canVerify ? ref.watch(pendingVerificationCountProvider) : 0;
    final lockedForPranks = access.can(AdminPrivilege.prankAppeals)
        ? ref.watch(prankLockedCountProvider)
        : 0;

    // Real-time arrivals: the notifyVerificationArrival Cloud Function writes
    // an admin_notifications document when a citizen finishes setting up or
    // resubmits. Show it the moment it lands. (Only for accounts that verify
    // users: the notifications are theirs alone.)
    if (canVerify) {
      ref.listen<AsyncValue<AdminNotification>>(adminArrivalProvider, (
        previous,
        next,
      ) {
        // A reload or an error keeps the last value; that is not a new alert.
        if (next.isLoading || next.hasError) return;

        final arrival = next.value;
        if (arrival == null || !context.mounted) return;
        if (previous?.value?.id == arrival.id) return;

        // The same "report updated" chime the dispatcher hears. The provider
        // above only lets genuinely new alerts through, so this rings once
        // per arrival and never for the backlog loaded at sign-in.
        ref.read(reportUpdateSoundProvider).play();

        // Slides in from the top of the screen (see AdminNotificationBanner).
        ref.read(adminBannerProvider.notifier).show(arrival);
      });
    }

    // A banner was clicked: read it, go to the verification queue and, when
    // it is about one account, open that account's review dialog.
    void openNotification(AdminNotification n) {
      ref.read(adminNotificationMarksProvider.notifier).markRead(n.id);
      nav.select(SuperAdminTabs.userVerification);

      final users = ref.read(citizenUsersProvider).value ?? const [];
      for (final user in users) {
        if (user.uid == n.userId) {
          showUserReviewDialog(context, user);
          return;
        }
      }
    }

    // From the All Reports table: open the Global Map on that report.
    void showOnMap(String reportId) {
      ref.read(globalMapProvider.notifier).showReport(reportId);
      nav.select(SuperAdminTabs.globalMap);
    }

    // Sidebar divider above the first oversight tab that is shown (All
    // Reports when present, else the next one) and above Profile.
    final firstOversight = visible.indexWhere(
      (t) => t >= SuperAdminTabs.allReports && t < SuperAdminTabs.profile,
    );

    return DashboardShell(
      items: [for (final tab in visible) _items[tab]],
      selectedIndex: visible.indexOf(selected),
      onSelect: (position) => nav.select(visible[position]),
      dividersBefore: {
        if (firstOversight != -1) firstOversight,
        visible.indexOf(SuperAdminTabs.profile),
      },
      // Floats above every tab: the notification banners, from the top.
      overlay: Positioned.fill(
        child: Stack(
          children: [AdminNotificationBannerStack(onOpen: openNotification)],
        ),
      ),
      badgeCounts: {
        if (visible.contains(SuperAdminTabs.userVerification))
          visible.indexOf(SuperAdminTabs.userVerification):
              pendingVerifications,
        if (visible.contains(SuperAdminTabs.prankAppeals))
          visible.indexOf(SuperAdminTabs.prankAppeals): lockedForPranks,
      },
      // Top right of the header: the notification bell (same pattern as the
      // Dispatcher's), then the profile chip.
      headerTrailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Everyone sees the shared clock; only the primary Super Admin may
          // change it (it moves every dashboard and the Cloud Functions).
          ClockChip(canEdit: access.isPrimary, onDark: true),
          const SizedBox(width: 10),
          // The bell announces accounts waiting for verification.
          if (canVerify) ...[
            AdminAlertsBell(
              onDark: true,
              onOpen: (item) {
                nav.select(SuperAdminTabs.userVerification);

                // An alert about one account opens that account's review
                // dialog; the digest only switches to the queue.
                final user = item.user;
                if (user != null) showUserReviewDialog(context, user);
              },
            ),
            const SizedBox(width: 14),
          ],
          SessionChip(
            onDark: true,
            name: admin?.fullName ?? 'Super Admin',
            roleLabel: access.isPrimary ? 'Super Admin' : 'Sub-Role Admin',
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
        SuperAdminTabs.adminAccounts => const AdminAccountsView(),
        SuperAdminTabs.emergencyServices => const EmergencyServicesView(),
        SuperAdminTabs.userVerification => const UserVerificationView(),
        SuperAdminTabs.guardianConsent => const GuardianConsentView(),
        SuperAdminTabs.prankAppeals => const PrankAppealsView(),
        SuperAdminTabs.allReports => GlobalReportsView(
            // "Show on map" is offered only to accounts that may open the map.
            onShowOnMap:
                access.can(AdminPrivilege.globalMap) ? showOnMap : null,
          ),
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
