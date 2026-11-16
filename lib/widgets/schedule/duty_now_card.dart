import 'package:flutter/material.dart';
import '/services/clock/app_clock.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/providers/schedule_providers.dart';
import '/utils/app_colors.dart';
import '/utils/duty_schedule.dart';
import '/utils/schedule_time.dart';
import '/widgets/common/dialog_kit.dart';
import '/utils/glass_dashboard_theme.dart';

/// Who the schedule says is working right now, one row per responder.
class DutyNowCard extends ConsumerWidget {
  const DutyNowCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final entries = ref.watch(dutyRosterProvider);
    final now = ref.watch(scheduleClockProvider).value ?? AppClock.now();
    final localToday = now.toUtc().add(phUtcOffset).day;

    return Container(
      decoration: panelDecoration(context, radius: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.all(18),
            child: Text(
              'On Duty Now',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
            ),
          ),
          const Divider(height: 1),
          if (entries.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 36),
              child: Center(
                child: Text(
                  'No responders yet.',
                  style: TextStyle(color: AppColors.text3),
                ),
              ),
            )
          else
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 380),
              child: ListView.separated(
                shrinkWrap: true,
                itemCount: entries.length,
                separatorBuilder: (_, _) => const Divider(height: 1),
                itemBuilder: (context, i) =>
                    _DutyRow(entry: entries[i], localToday: localToday),
              ),
            ),
        ],
      ),
    );
  }
}

class _DutyRow extends StatelessWidget {
  final DutyRosterEntry entry;
  final int localToday;

  const _DutyRow({required this.entry, required this.localToday});

  @override
  Widget build(BuildContext context) {
    final decision = entry.decision;

    final String label;
    final DialogTone tone;
    String? detail;

    if (decision.onDuty) {
      label = 'On duty';
      tone = DialogTone.success;

      final end = decision.windowEnd;

      if (end != null) {
        detail =
            'until ${formatClock(end.hour * 60 + end.minute)}'
            '${end.day == localToday ? '' : ' (+1)'}';
      }
    } else if (decision.reason == DutyReason.onLeave) {
      label = 'On leave';
      tone = DialogTone.warning;
    } else if (!entry.hasSchedule) {
      label = 'No schedule';
      tone = DialogTone.neutral;
    } else {
      label = 'Off duty';
      tone = DialogTone.neutral;
    }

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  entry.responder.fullName,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: AppColors.text1,
                  ),
                ),
                Text(
                  entry.team?.teamName ??
                      (entry.responder.isPartner ? 'Partner officer' : 'No team'),
                  style: const TextStyle(fontSize: 12.5, color: AppColors.text2),
                ),
              ],
            ),
          ),
          if (detail != null) ...[
            Text(
              detail,
              style: const TextStyle(fontSize: 12.5, color: AppColors.text2),
            ),
            const SizedBox(width: 10),
          ],
          DialogStatusBadge(label: label, tone: tone),
        ],
      ),
    );
  }
}
