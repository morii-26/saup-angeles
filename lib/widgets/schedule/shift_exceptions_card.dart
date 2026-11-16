import 'package:flutter/material.dart';
import '/services/clock/app_clock.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/enum/shift_exception_type.dart';
import '/models/shift_exception_model.dart';
import '/providers/schedule_providers.dart';
import '/utils/app_colors.dart';
import '/utils/schedule_labels.dart';
import '/utils/schedule_time.dart';
import '/utils/snackbar_helper.dart';
import '/viewmodels/schedule_actions.dart';
import '/widgets/common/app_dialog.dart';
import '/widgets/common/dialog_kit.dart';
import 'exception_dialog.dart';
import 'schedule_fields.dart';
import '/utils/glass_dashboard_theme.dart';

/// Upcoming one-off changes (today onwards): leave, swaps, extra shifts and
/// overtime, with Add Exception and Swap Shift buttons.
class ShiftExceptionsCard extends ConsumerWidget {
  const ShiftExceptionsCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final exceptionsAsync = ref.watch(shiftExceptionsProvider);
    final owners = ref.watch(scheduleOwnersProvider);
    final now = ref.watch(scheduleClockProvider).value ?? AppClock.now();
    final today = dateKey(now.toUtc().add(phUtcOffset));

    return Container(
      decoration: panelDecoration(context, radius: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.all(18),
            child: Wrap(
              spacing: 10,
              runSpacing: 10,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                const Text(
                  'Leave, Swaps & Extra Shifts',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                ),
                OutlinedButton.icon(
                  onPressed: () => showAppDialog(
                    context: context,
                    barrierDismissible: false,
                    builder: (_) => const ExceptionDialog(
                      initialType: ShiftExceptionType.swap,
                    ),
                  ),
                  icon: const Icon(Icons.swap_horiz, size: 18),
                  label: const Text('Swap Shift'),
                ),
                ElevatedButton.icon(
                  onPressed: () => showAppDialog(
                    context: context,
                    barrierDismissible: false,
                    builder: (_) => const ExceptionDialog(),
                  ),
                  icon: const Icon(Icons.event_busy_outlined),
                  label: const Text('Add Exception'),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          exceptionsAsync.when(
            loading: () => const Padding(
              padding: EdgeInsets.symmetric(vertical: 40),
              child: Center(child: CircularProgressIndicator()),
            ),
            error: (_, _) => const Padding(
              padding: EdgeInsets.all(18),
              child: Text(
                'Could not load leave and swaps.',
                style: TextStyle(color: AppColors.error),
              ),
            ),
            data: (all) {
              final upcoming = [
                for (final e in all)
                  if (e.date.compareTo(today) >= 0) e,
              ];

              if (upcoming.isEmpty) {
                return const Padding(
                  padding: EdgeInsets.symmetric(vertical: 36),
                  child: Center(
                    child: Text(
                      'No upcoming leave, swaps or extra shifts.',
                      style: TextStyle(color: AppColors.text3),
                    ),
                  ),
                );
              }

              return Column(
                children: [
                  for (var i = 0; i < upcoming.length; i++) ...[
                    if (i > 0) const Divider(height: 1),
                    _ExceptionRow(
                      exception: upcoming[i],
                      all: all,
                      owners: owners,
                    ),
                  ],
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

class _ExceptionRow extends ConsumerWidget {
  final ShiftExceptionModel exception;
  final List<ShiftExceptionModel> all;
  final ScheduleOwners owners;

  const _ExceptionRow({
    required this.exception,
    required this.all,
    required this.owners,
  });

  IconData get _icon {
    switch (exception.type) {
      case ShiftExceptionType.leave:
        return Icons.event_busy_outlined;
      case ShiftExceptionType.swap:
        return Icons.swap_horiz;
      case ShiftExceptionType.extra:
        return Icons.add_alarm_outlined;
      case ShiftExceptionType.overtime:
        return Icons.more_time_outlined;
    }
  }

  DialogTone get _tone {
    switch (exception.type) {
      case ShiftExceptionType.leave:
      case ShiftExceptionType.swap:
        return DialogTone.warning;
      case ShiftExceptionType.extra:
      case ShiftExceptionType.overtime:
        return DialogTone.info;
    }
  }

  String get _detail {
    final other = exception.swapWithOwnerID.isEmpty
        ? ''
        : owners.label(exception.ownerType, exception.swapWithOwnerID);
    final times = exception.startTime.isNotEmpty && exception.endTime.isNotEmpty
        ? timesLabel(exception.startTime, exception.endTime)
        : '';

    switch (exception.type) {
      case ShiftExceptionType.leave:
        return 'Not working the shift that starts this day';
      case ShiftExceptionType.swap:
        return 'Gives the shift to $other${times.isEmpty ? '' : ' · $times'}';
      case ShiftExceptionType.extra:
        final base = 'Extra shift $times';

        return other.isEmpty ? base : 'Covers for $other · $times';
      case ShiftExceptionType.overtime:
        return 'Works until ${exception.endTime}';
    }
  }

  /// A swap is two documents (the giver's swap, the cover's extra); both go
  /// together so a swap is never left half removed.
  List<String> _idsToDelete() {
    final ids = [exception.id];

    if (exception.swapWithOwnerID.isNotEmpty) {
      for (final other in all) {
        if (other.id != exception.id &&
            other.date == exception.date &&
            other.ownerType == exception.ownerType &&
            other.ownerID == exception.swapWithOwnerID &&
            other.swapWithOwnerID == exception.ownerID) {
          ids.add(other.id);
        }
      }
    }

    return ids;
  }

  Future<void> _delete(BuildContext context, WidgetRef ref) async {
    final isSwap = exception.swapWithOwnerID.isNotEmpty;

    final confirmed = await confirmScheduleDelete(
      context,
      title: isSwap ? 'Remove Swap' : 'Remove Entry',
      message: isSwap
          ? 'This removes both sides of the swap, so the original shift '
                'applies again.'
          : 'This removes it from the schedule.',
      confirmLabel: 'Remove',
    );

    if (!confirmed || !context.mounted) return;

    final actions = ref.read(scheduleActionsProvider);

    if (actions == null) return;

    final error = await actions.deleteExceptions(_idsToDelete());

    if (!context.mounted) return;

    if (error != null) {
      SnackbarHelper.showError(context, error);
    } else {
      SnackbarHelper.showSuccess(context, 'Removed.');
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
      child: Row(
        children: [
          Icon(_icon, color: _tone.color),
          const SizedBox(width: 12),
          SizedBox(
            width: 110,
            child: Text(
              scheduleDateLabel(exception.date),
              style: const TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
                color: AppColors.text1,
              ),
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      owners.label(exception.ownerType, exception.ownerID),
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: AppColors.text1,
                      ),
                    ),
                    DialogStatusBadge(
                      label: exceptionTypeLabel(exception.type),
                      tone: _tone,
                    ),
                  ],
                ),
                const SizedBox(height: 3),
                Text(
                  exception.note.isEmpty
                      ? _detail
                      : '$_detail · ${exception.note}',
                  style: const TextStyle(fontSize: 12.5, color: AppColors.text2),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Remove',
            icon: const Icon(Icons.delete_outline),
            onPressed: () => _delete(context, ref),
          ),
        ],
      ),
    );
  }
}
