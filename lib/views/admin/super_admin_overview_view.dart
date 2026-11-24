import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/enum/emergency_type.dart';
import '/enum/report_status.dart';
import '/models/admin/admin_privilege.dart';
import '/models/report_model.dart';
import '/providers/admin/admin_access_provider.dart';
import '/providers/admin/dispatcher_admin_provider.dart';
import '/providers/admin/emergency_service_provider.dart';
import '/providers/admin/global_report_provider.dart';
import '/providers/admin/user_verification_provider.dart';
import '/providers/response_time_provider.dart';
import '/utils/admin/department_style.dart';
import '/utils/app_colors.dart';
import '/widgets/admin/station_status_card.dart';
import '/widgets/common/dashboard_stat_card.dart';
import '/widgets/common/response_time_card.dart';

/// Super Admin landing tab: the same stat-card row and section cards as the
/// dispatcher's Dashboard tab, fed by the live admin streams.
class SuperAdminOverviewView extends ConsumerWidget {
  const SuperAdminOverviewView({super.key});

  /// "-" while a stream hasn't delivered yet, so 0 always means a real zero.
  String _count(int? value) => value?.toString() ?? '-';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // A sub-role account sees only the parts its privileges cover: the
    // stations and dispatcher list are open to every signed-in account, but
    // citizen accounts and reports are read only with the matching
    // privilege, so those streams are opened only then.
    final access = ref.watch(adminAccessProvider);
    final canReports =
        access.can(AdminPrivilege.allReports) ||
        access.can(AdminPrivilege.globalMap);
    final canVerify = access.can(AdminPrivilege.verifyUsers);

    final dispatchers = ref.watch(dispatcherAccountsProvider).value;
    final services = ref.watch(emergencyServicesProvider).value;
    // The verification queue (set-up accounts only), so this count matches
    // the User Verification table.
    final citizens =
        canVerify ? ref.watch(verificationQueueUsersProvider).value : null;
    final reports = canReports ? ref.watch(globalReportsProvider).value : null;

    final activeStations = services?.where((s) => s.isActive).length;
    final pendingVerification = citizens?.where((u) => !u.isVerified && !u.isRejected).length;
    final activeReports =
        reports?.where((r) => !r.status.isClosed).length;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          DashboardStatRow(
            cards: [
              if (canReports)
              DashboardStatCard(
                icon: Icons.emergency_rounded,
                iconBg: AppColors.priorityHighBg,
                iconColor: AppColors.priorityHigh,
                value: _count(activeReports),
                label: 'Active Reports',
                note: 'Across Police, Fire and Medical & Rescue',
              ),
              if (access.can(AdminPrivilege.dispatcherAccounts))
              DashboardStatCard(
                icon: Icons.badge_outlined,
                iconBg: AppColors.infoBg,
                iconColor: AppColors.info,
                value: _count(dispatchers?.length),
                label: 'Dispatchers',
                note: 'Accounts across all departments',
              ),
              DashboardStatCard(
                icon: Icons.local_hospital_outlined,
                iconBg: AppColors.priorityLowBg,
                iconColor: AppColors.priorityLow,
                value: _count(activeStations),
                label: 'Active Stations',
                note: services == null ? '' : 'Of ${services.length} total',
              ),
              if (canVerify)
              DashboardStatCard(
                icon: Icons.verified_user_outlined,
                iconBg: AppColors.priorityMediumBg,
                iconColor: AppColors.priorityMedium,
                value: _count(pendingVerification),
                label: 'Pending Verification',
                note: 'Citizen accounts awaiting review',
              ),
            ],
          ),
          const SizedBox(height: 24),
          // Response time and station health share one row: same width,
          // same header and body padding, and the same height (the row is
          // stretched, so the chart absorbs any difference). Stacked on a
          // narrow window.
          LayoutBuilder(
            builder: (context, constraints) {
              final stations = StationStatusCard(
                stations: services,
                dispatchers: dispatchers,
              );

              // Response times come from reports: without that privilege the
              // station card simply takes the whole row.
              if (!canReports) return stations;

              final responseTime = ResponseTimeCard(
                frame: ref.watch(responseTimeFrameProvider),
                onFrameChanged: (frame) =>
                    ref.read(responseTimeFrameProvider.notifier).select(frame),
                buckets: ref.watch(globalResponseTimeSeriesProvider),
                subtitle: 'All departments, dispatch to completion',
                fillHeight: constraints.maxWidth >= 900,
              );

              if (constraints.maxWidth < 900) {
                return Column(
                  children: [
                    responseTime,
                    const SizedBox(height: 24),
                    stations,
                  ],
                );
              }

              return IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(child: responseTime),
                    const SizedBox(width: 24),
                    Expanded(child: stations),
                  ],
                ),
              );
            },
          ),
          if (canReports) ...[
            const SizedBox(height: 24),
            _ReportsByDepartment(reports: reports),
          ],
          const SizedBox(height: 28),
        ],
      ),
    );
  }
}

class _ReportsByDepartment extends StatelessWidget {
  final List<ReportModel>? reports;

  const _ReportsByDepartment({required this.reports});

  @override
  Widget build(BuildContext context) {
    final all = reports;
    final total = all?.length ?? 0;

    int countOf(EmergencyType type) =>
        all?.where((r) => r.emergencyType == type).length ?? 0;

    return DashboardSectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(20, 16, 20, 16),
            child: Text(
              'Reports by Department',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: AppColors.text1,
              ),
            ),
          ),
          const Divider(height: 1, color: AppColors.border),
          if (all == null)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 40),
              child: Center(child: CircularProgressIndicator()),
            )
          else
            Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                children: [
                  for (final type in EmergencyType.values) ...[
                    _DepartmentRow(
                      type: type,
                      count: countOf(type),
                      total: total,
                    ),
                    if (type != EmergencyType.values.last)
                      const SizedBox(height: 16),
                  ],
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _DepartmentRow extends StatelessWidget {
  final EmergencyType type;
  final int count;
  final int total;

  const _DepartmentRow({
    required this.type,
    required this.count,
    required this.total,
  });

  @override
  Widget build(BuildContext context) {
    final fraction = total == 0 ? 0.0 : count / total;

    return Row(
      children: [
        Container(
          width: 36,
          height: 36,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: type.color.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(9),
          ),
          child: Icon(type.icon, size: 18, color: type.color),
        ),
        const SizedBox(width: 14),
        SizedBox(
          width: 90,
          child: Text(
            type.label,
            style: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: AppColors.text1,
            ),
          ),
        ),
        Expanded(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: LinearProgressIndicator(
              value: fraction,
              minHeight: 8,
              backgroundColor: AppColors.dashBg,
              valueColor: AlwaysStoppedAnimation<Color>(type.color),
            ),
          ),
        ),
        const SizedBox(width: 14),
        SizedBox(
          width: 44,
          child: Text(
            '$count',
            textAlign: TextAlign.end,
            style: const TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: AppColors.text1,
            ),
          ),
        ),
      ],
    );
  }
}
