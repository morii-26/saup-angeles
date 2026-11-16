import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/providers/schedule_providers.dart';
import '/providers/team_provider.dart';
import '/utils/app_colors.dart';
import '/widgets/common/dialog_kit.dart';
import '/widgets/schedule/duty_now_card.dart';
import '/widgets/schedule/shift_exceptions_card.dart';
import '/widgets/schedule/weekly_schedule_card.dart';
import '/utils/glass_dashboard_theme.dart';

/// The Schedule tab: who works when. Weekly shifts per team (or per
/// responder), leave / swaps / extra shifts for specific dates, and who the
/// schedule says is on duty right now.
///
/// This tab only edits and shows the schedule. The Cloud Function
/// applyDutySchedule (functions/duty_schedule.js) is what switches
/// `isOnDuty` from it, which is what the info banner explains.
class ScheduleView extends ConsumerWidget {
  const ScheduleView({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Keep the live team list running for the whole tab.
    ref.watch(teamProvider);

    final roster = ref.watch(dutyRosterProvider);

    // Each responder counts once: on duty, else no schedule, else off duty.
    final onDuty = roster.where((e) => e.decision.onDuty).length;
    final noSchedule = roster
        .where((e) => !e.decision.onDuty && !e.hasSchedule)
        .length;
    final offDuty = roster.length - onDuty - noSchedule;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const DialogCallout(
            tone: DialogTone.info,
            title: 'How the schedule is applied',
            message:
                'Each responder with a shift is switched On Duty or Off Duty '
                'automatically, checked about every 5 minutes. A manual '
                'switch on the Responders tab stays until the next shift '
                'change. A responder on an incident finishes it before going '
                'off duty. Responders with no shift are not affected.',
          ),
          const SizedBox(height: 20),
          Wrap(
            spacing: 16,
            runSpacing: 16,
            children: [
              _KpiCard(
                label: 'On duty now',
                value: onDuty,
                icon: Icons.check_circle_outline,
                color: AppColors.success,
                background: AppColors.successBg,
              ),
              _KpiCard(
                label: 'Off duty / on leave',
                value: offDuty,
                icon: Icons.bedtime_outlined,
                color: AppColors.slateLight,
                background: AppColors.tableHeaderBg,
              ),
              _KpiCard(
                label: 'No schedule yet',
                value: noSchedule,
                icon: Icons.event_busy_outlined,
                color: AppColors.warning,
                background: AppColors.warningBg,
              ),
            ],
          ),
          const SizedBox(height: 24),
          const WeeklyScheduleCard(),
          const SizedBox(height: 24),
          const ShiftExceptionsCard(),
          const SizedBox(height: 24),
          const DutyNowCard(),
        ],
      ),
    );
  }
}

class _KpiCard extends StatelessWidget {
  final String label;
  final int value;
  final IconData icon;
  final Color color;
  final Color background;

  const _KpiCard({
    required this.label,
    required this.value,
    required this.icon,
    required this.color,
    required this.background,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 240,
      padding: const EdgeInsets.all(18),
      decoration: panelDecoration(context, radius: 12),
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: background,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, color: color),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '$value',
                  style: const TextStyle(
                    fontSize: 24,
                    fontWeight: FontWeight.w700,
                    color: AppColors.text1,
                  ),
                ),
                Text(
                  label,
                  style: const TextStyle(fontSize: 12.5, color: AppColors.text2),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
