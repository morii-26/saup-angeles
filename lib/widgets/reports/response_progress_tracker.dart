import 'package:flutter/material.dart';

import '/enum/report_status.dart';
import '/models/response_model.dart';
import '/utils/app_colors.dart';

/// The "Overall Progress" milestone bar for ONE service's response:
///
///   Pending -> Accepted -> Dispatched -> On Scene -> Resolved
///
/// A thick rounded track fills up to the current step; each step is a node on
/// the track with its name (and the time it was reached) underneath, and
/// "Step 3 of 5" at the right, like a delivery tracker.
///
/// It is drawn from [response], the live `responses/{reportID}_{serviceType}`
/// document the dialog is already subscribed to, so when a responder moves
/// forward the filled part animates to the new step by itself.
///
/// Shown only for the viewer's OWN department's response. Other services keep
/// the compact status badges (see ServiceStatusesSection).
class ResponseProgressTracker extends StatelessWidget {
  const ResponseProgressTracker({
    super.key,
    required this.response,
    this.reportedAt,
  });

  final ResponseModel response;

  /// When the report came in: the time shown under "Pending" if the response
  /// document has no creation time of its own.
  final DateTime? reportedAt;

  static const _steps = ReportStatus.values;

  static String _label(ReportStatus status) => switch (status) {
        ReportStatus.pending => 'Pending',
        ReportStatus.accepted => 'Accepted',
        ReportStatus.dispatched => 'Dispatched',
        ReportStatus.onScene => 'On Scene',
        ReportStatus.resolved => 'Resolved',
      };

  /// When each step was reached, from the response document.
  DateTime? _reachedAt(ReportStatus status) => switch (status) {
        ReportStatus.pending => response.createdAt ?? reportedAt,
        ReportStatus.accepted => response.acceptedAt,
        ReportStatus.dispatched => response.dispatchedAt,
        ReportStatus.onScene => response.arrivedAt,
        ReportStatus.resolved => response.resolvedAt,
      };

  static const _months = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];

  static String _date(DateTime t) {
    final l = t.toLocal();

    return '${_months[l.month - 1]} ${l.day}';
  }

  static String _time(DateTime t) {
    final l = t.toLocal();
    final hour = l.hour % 12 == 0 ? 12 : l.hour % 12;

    return '$hour:${l.minute.toString().padLeft(2, '0')} '
        '${l.hour < 12 ? 'AM' : 'PM'}';
  }

  @override
  Widget build(BuildContext context) {
    final current = response.status.index;
    final last = _steps.length - 1;
    final isDone = response.status == ReportStatus.resolved;

    return Semantics(
      container: true,
      label: 'Response progress: ${_label(response.status)}, '
          'step ${current + 1} of ${_steps.length}',
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.fromLTRB(18, 14, 18, 14),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: AppColors.border),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Expanded(
                  child: Text(
                    'Response Progress',
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      color: AppColors.text1,
                    ),
                  ),
                ),
                Text(
                  'Step ${current + 1} of ${_steps.length}',
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w800,
                    color: isDone ? const Color(0xFF15803D) : AppColors.brand,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            LayoutBuilder(
              builder: (context, box) {
                final column = box.maxWidth / _steps.length;

                return Column(
                  children: [
                    SizedBox(
                      height: 28,
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          // The track runs from the first node's centre to the
                          // last node's centre.
                          Positioned(
                            left: column / 2,
                            right: column / 2,
                            child: Stack(
                              children: [
                                Container(
                                  height: 10,
                                  decoration: BoxDecoration(
                                    color: AppColors.brandWith(0.14),
                                    borderRadius: BorderRadius.circular(5),
                                  ),
                                ),
                                TweenAnimationBuilder<double>(
                                  tween: Tween(end: current / last),
                                  duration: const Duration(milliseconds: 500),
                                  curve: Curves.easeOutCubic,
                                  builder: (context, value, _) => Align(
                                    alignment: Alignment.centerLeft,
                                    child: FractionallySizedBox(
                                      widthFactor: value.clamp(0.0, 1.0).toDouble(),
                                      child: Container(
                                        height: 10,
                                        decoration: BoxDecoration(
                                          color: isDone
                                              ? const Color(0xFF15803D)
                                              : AppColors.brand,
                                          borderRadius:
                                              BorderRadius.circular(5),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Row(
                            children: [
                              for (var i = 0; i < _steps.length; i++)
                                Expanded(
                                  child: Center(
                                    child: _Node(
                                      state: i < current
                                          ? _NodeState.done
                                          : (i == current
                                              ? (isDone
                                                  ? _NodeState.done
                                                  : _NodeState.current)
                                              : _NodeState.upcoming),
                                      doneColor: isDone
                                          ? const Color(0xFF15803D)
                                          : AppColors.brand,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        for (var i = 0; i < _steps.length; i++)
                          Expanded(
                            child: _StepLabel(
                              name: _label(_steps[i]),
                              reached: i <= current,
                              isCurrent: i == current,
                              date: i <= current && _reachedAt(_steps[i]) != null
                                  ? _date(_reachedAt(_steps[i])!)
                                  : null,
                              time: i <= current && _reachedAt(_steps[i]) != null
                                  ? _time(_reachedAt(_steps[i])!)
                                  : null,
                            ),
                          ),
                      ],
                    ),
                  ],
                );
              },
            ),
            if (response.isUnrouted &&
                response.status == ReportStatus.pending) ...[
              const SizedBox(height: 10),
              const Text(
                'Waiting to be routed to a station.',
                style: TextStyle(fontSize: 12, color: AppColors.text2),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

enum _NodeState { done, current, upcoming }

class _Node extends StatelessWidget {
  const _Node({required this.state, required this.doneColor});

  final _NodeState state;
  final Color doneColor;

  @override
  Widget build(BuildContext context) {
    switch (state) {
      case _NodeState.done:
        return Container(
          width: 24,
          height: 24,
          decoration: BoxDecoration(
            color: doneColor,
            shape: BoxShape.circle,
            border: Border.all(color: Colors.white, width: 2),
          ),
          child: const Icon(Icons.check, size: 14, color: Colors.white),
        );
      case _NodeState.current:
        return Container(
          width: 28,
          height: 28,
          decoration: BoxDecoration(
            color: Colors.white,
            shape: BoxShape.circle,
            border: Border.all(color: AppColors.brand, width: 3),
            boxShadow: [
              BoxShadow(
                color: AppColors.brandWith(0.30),
                blurRadius: 8,
                spreadRadius: 1,
              ),
            ],
          ),
          child: Center(
            child: Container(
              width: 10,
              height: 10,
              decoration: const BoxDecoration(
                color: AppColors.brand,
                shape: BoxShape.circle,
              ),
            ),
          ),
        );
      case _NodeState.upcoming:
        return Container(
          width: 22,
          height: 22,
          decoration: BoxDecoration(
            color: Colors.white,
            shape: BoxShape.circle,
            border: Border.all(color: AppColors.border, width: 2),
          ),
        );
    }
  }
}

class _StepLabel extends StatelessWidget {
  const _StepLabel({
    required this.name,
    required this.reached,
    required this.isCurrent,
    required this.date,
    required this.time,
  });

  final String name;
  final bool reached;
  final bool isCurrent;
  final String? date;
  final String? time;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 2),
      child: Column(
        children: [
          Text(
            name,
            textAlign: TextAlign.center,
            softWrap: true,
            style: TextStyle(
              fontSize: 12,
              fontWeight: isCurrent ? FontWeight.w800 : FontWeight.w600,
              color: reached ? AppColors.text1 : AppColors.text3,
            ),
          ),
          if (date != null) ...[
            const SizedBox(height: 2),
            Text(
              date!,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 11, color: AppColors.text2),
            ),
            Text(
              time!,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 11, color: AppColors.text2),
            ),
          ],
        ],
      ),
    );
  }
}
