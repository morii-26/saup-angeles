import 'package:flutter/material.dart';
import '/services/clock/app_clock.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/models/audit/audit_log_entry.dart';
import '/providers/admin/audit_log_provider.dart';
import '/providers/admin/super_admin_navigation_provider.dart';
import '/utils/app_colors.dart';
import '/utils/super_admin_tabs.dart';
import '/widgets/common/dashboard_stat_card.dart';

/// "Recent Activity": the latest entries of the audit trail (the last 24
/// hours, live), with a link to the full Audit Logs tab.
class RecentActivityCard extends ConsumerWidget {
  const RecentActivityCard({super.key});

  static const _shown = 8;

  /// "Just now", "5 min ago", "3 h ago", or the date for older entries.
  static String _ago(DateTime? time, DateTime now) {
    // Waiting for the server timestamp: it just happened.
    if (time == null) return 'Just now';

    final d = now.difference(time);

    if (d.inSeconds < 60) return 'Just now';
    if (d.inMinutes < 60) return '${d.inMinutes} min ago';
    if (d.inHours < 24) return '${d.inHours} h ago';

    return '${time.month}/${time.day}/${time.year}';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final logs = ref.watch(auditLogsProvider);
    final names = ref.watch(auditActorNamesProvider);
    final now = ref.watch(auditClockProvider).value ?? AppClock.now();

    return DashboardSectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(20, 16, 20, 4),
            child: Text(
              'Recent Activity',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: AppColors.text1,
              ),
            ),
          ),
          const Padding(
            padding: EdgeInsets.fromLTRB(20, 0, 20, 14),
            child: Text(
              'Latest system events, updated live',
              style: TextStyle(fontSize: 12, color: AppColors.text2),
            ),
          ),
          const Divider(height: 1, color: AppColors.border),
          logs.when(
            loading: () => const Padding(
              padding: EdgeInsets.symmetric(vertical: 40),
              child: Center(child: CircularProgressIndicator()),
            ),
            error: (_, _) => const Padding(
              padding: EdgeInsets.all(24),
              child: Text(
                'Could not load recent activity.',
                style: TextStyle(fontSize: 13, color: AppColors.text2),
              ),
            ),
            data: (entries) {
              if (entries.isEmpty) {
                return const Padding(
                  padding: EdgeInsets.all(24),
                  child: Text(
                    'No activity in the last 24 hours.',
                    style: TextStyle(fontSize: 13, color: AppColors.text2),
                  ),
                );
              }

              return Column(
                children: [
                  for (final entry in entries.take(_shown)) ...[
                    _Row(entry: entry, names: names, now: now),
                    const Divider(height: 1, color: AppColors.border),
                  ],
                ],
              );
            },
          ),
          InkWell(
            onTap: () => ref
                .read(superAdminNavigationProvider.notifier)
                .select(SuperAdminTabs.auditLogs),
            borderRadius:
                const BorderRadius.vertical(bottom: Radius.circular(12)),
            child: const Padding(
              padding: EdgeInsets.symmetric(vertical: 13),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    'View Full Audit Log',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: AppColors.brand,
                    ),
                  ),
                  SizedBox(width: 6),
                  Icon(Icons.arrow_forward_rounded,
                      size: 16, color: AppColors.brand),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({required this.entry, required this.names, required this.now});

  final AuditLogEntry entry;
  final Map<String, String> names;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final name =
        entry.actorName.isNotEmpty ? entry.actorName : (names[entry.actorId] ?? '');
    final who = name.isEmpty ? entry.actorType : '$name (${entry.actorType})';

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            margin: const EdgeInsets.only(top: 5),
            width: 8,
            height: 8,
            decoration: const BoxDecoration(
              color: AppColors.brand,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  entry.actionLabel,
                  softWrap: true,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: AppColors.text1,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  who,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 12, color: AppColors.text2),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Text(
            RecentActivityCard._ago(entry.createdAt, now),
            style: const TextStyle(fontSize: 11.5, color: AppColors.text2),
          ),
        ],
      ),
    );
  }
}
