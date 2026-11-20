import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/models/backup/backup_audience.dart';
import '/models/backup/backup_status.dart';
import '/providers/backup_provider.dart';
import '/providers/clock_provider.dart';
import '/services/clock/app_clock.dart';
import '/utils/admin/date_format.dart';
import '/utils/app_colors.dart';
import '/utils/backup_format.dart';
import '/utils/glass_dashboard_theme.dart';
import '/utils/relative_time.dart';
import '/widgets/backup/auto_backup_schedule_controls.dart';
import '/widgets/common/dialog_kit.dart';

/// "Daily automatic backup": when the last one ran, whether it worked, and
/// when the next one is due. Shown on Backup & Restore in BOTH dashboards;
/// the audience decides whose status it is (the whole system for a Super
/// Admin, one station for a dispatcher).
///
/// The backup itself is functions/daily_backup.js; this card reads
/// `backup_status` and never starts a backup. Its on / off switch and daily
/// time picker ([AutoBackupScheduleControls]) change the schedule through
/// the setBackupSchedule function.
class AutoBackupStatusCard extends ConsumerWidget {
  const AutoBackupStatusCard({super.key, required this.audience});

  final BackupAudience audience;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = ref.watch(backupStatusProvider(audience));

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: panelDecoration(context, radius: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Daily automatic backup',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w700,
              color: AppColors.text1,
            ),
          ),
          const SizedBox(height: 12),
          status.when(
            loading: () => const Padding(
              padding: EdgeInsets.all(12),
              child: Center(child: CircularProgressIndicator()),
            ),
            error: (_, __) => const DialogCallout(
              tone: DialogTone.warning,
              message: 'The status of the automatic backup could not be '
                  'loaded. Your manual backups below still work.',
            ),
            data: (s) => _Body(status: s, audience: audience),
          ),
        ],
      ),
    );
  }
}

class _Body extends ConsumerStatefulWidget {
  const _Body({required this.status, required this.audience});

  final BackupStatus status;
  final BackupAudience audience;

  @override
  ConsumerState<_Body> createState() => _BodyState();
}

class _BodyState extends ConsumerState<_Body> {
  Timer? _tick;

  @override
  void initState() {
    super.initState();

    // "Today at ..." / "Due now" follow the dashboard clock as it moves.
    _tick = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Rebuild at once when somebody changes the dashboard clock.
    ref.watch(clockRevisionProvider);

    final status = widget.status;
    final audience = widget.audience;
    final real = AppClock.realNow();
    final custom = AppClock.instance.settings.isCustom;
    final health = status.health(real, customClock: custom);

    // Shown by the dashboard clock, like the "next backup" beside it; an
    // older status without it falls back to the real time.
    final success = status.lastSuccessShown;
    final shownNow =
        status.lastSuccessAppAt != null ? AppClock.now() : real;
    final what = audience.isSuperAdmin
        ? 'the reports and audit logs of the whole system'
        : 'your station\'s reports and responses';

    final (color, bg, icon, label) = switch (health) {
      BackupHealth.ok => (
          AppColors.success,
          AppColors.successBg,
          Icons.check_circle_outline,
          'Working',
        ),
      BackupHealth.running => (
          AppColors.active,
          AppColors.activeBg,
          Icons.sync,
          'Backing up now',
        ),
      BackupHealth.disabled => (
          AppColors.text2,
          AppColors.activeBg,
          Icons.pause_circle_outline,
          'Off',
        ),
      BackupHealth.failed => (
          AppColors.urgent,
          AppColors.urgentBg,
          Icons.error_outline,
          'Last run failed',
        ),
      BackupHealth.overdue => (
          AppColors.warning,
          AppColors.warningBg,
          Icons.schedule,
          'Overdue',
        ),
      BackupHealth.never => (
          AppColors.text2,
          AppColors.activeBg,
          Icons.hourglass_empty,
          'Not run yet',
        ),
    };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          status.autoEnabled
              ? 'A backup of $what is saved on its own every day at '
                  '${status.timeLabel} (Philippine time, by the dashboard '
                  'clock), within ${BackupStatus.checkEveryMinutes} minutes '
                  'of that time. The newest ${status.keepDaily} are kept; '
                  'backups you make yourself are never removed.'
              : 'Automatic backups are off, so nothing is saved on its own. '
                  'Backups you make yourself with "Back Up Now" below still '
                  'work, and the ones already saved are kept.',
          style: const TextStyle(fontSize: 13, height: 1.45, color: AppColors.text2),
        ),
        const SizedBox(height: 14),
        AutoBackupScheduleControls(status: status),
        const SizedBox(height: 16),
        Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            _Stat(
              title: 'Status',
              child: _StatusChip(color: color, bg: bg, icon: icon, label: label),
            ),
            _Stat(
              title: 'Last successful backup',
              child: success == null
                  ? const Text('None yet', style: _value)
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(relativeTimeLabel(success, shownNow), style: _value),
                        Text(
                          '${formatDateTime(success)}'
                          '${status.lastSizeBytes > 0 ? ' - ${formatBytes(status.lastSizeBytes)}' : ''}',
                          style: _hint,
                        ),
                      ],
                    ),
            ),
            _Stat(
              title: 'Next automatic backup',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(status.nextRunLabel(AppClock.now()), style: _value),
                  if (status.autoEnabled)
                    Text(
                      [
                        status.nextRunDate(AppClock.now()),
                        'Philippine time',
                      ].whereType<String>().join(' - '),
                      style: _hint,
                    ),
                ],
              ),
            ),
          ],
        ),
        if (health == BackupHealth.failed) ...[
          const SizedBox(height: 14),
          DialogCallout(
            tone: DialogTone.danger,
            title: 'The last automatic backup did not finish',
            message: '${status.lastError.isEmpty ? 'No reason was recorded.' : status.lastError} '
                'It tries again within the hour. You can also use '
                '"Back Up Now" below.',
          ),
        ] else if (health == BackupHealth.overdue) ...[
          const SizedBox(height: 14),
          const DialogCallout(
            tone: DialogTone.warning,
            title: 'No automatic backup for over a day',
            message: 'The schedule may not be running. Use "Back Up Now" '
                'below and tell your administrator.',
          ),
        ],
      ],
    );
  }

  static const _value = TextStyle(
    fontSize: 14,
    fontWeight: FontWeight.w600,
    color: AppColors.text1,
  );
  static const _hint = TextStyle(fontSize: 12, color: AppColors.text3);
}

class _Stat extends StatelessWidget {
  const _Stat({required this.title, required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: const BoxConstraints(minWidth: 200),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title.toUpperCase(),
            style: const TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.6,
              color: AppColors.text3,
            ),
          ),
          const SizedBox(height: 4),
          child,
        ],
      ),
    );
  }
}

class _StatusChip extends StatelessWidget {
  const _StatusChip({
    required this.color,
    required this.bg,
    required this.icon,
    required this.label,
  });

  final Color color;
  final Color bg;
  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: color),
          const SizedBox(width: 6),
          Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}
