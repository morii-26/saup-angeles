import 'package:flutter/material.dart';

import '/utils/app_colors.dart';
import '/utils/response_time.dart';
import '/utils/response_time_series.dart';
import 'dashboard_stat_card.dart';

/// "Average Response Time": the current period's average in big numbers, and a
/// bar chart of the last few periods, grouped Per Day / Week / Month / Year by
/// the segmented control. Used by the dispatcher home tab and the Super Admin
/// overview with their own data.
///
/// Laid out as a single compact column with the same header (title + one-line
/// subtitle, 16/20/4 and 0/20/14 padding) and 20px body padding as
/// [StationStatusCard], so the two read as a matching pair. Place it in a
/// half-width slot (see the Super Admin overview).
///
/// [fillHeight]: set it when the card sits in a parent that gives it a bounded
/// height (an `IntrinsicHeight` + `CrossAxisAlignment.stretch` row next to
/// another card). The chart then stretches to fill the card, so both cards end
/// up exactly the same height. Leave it false inside a scroll view column.
class ResponseTimeCard extends StatelessWidget {
  const ResponseTimeCard({
    super.key,
    required this.frame,
    required this.onFrameChanged,
    required this.buckets,
    this.subtitle = 'Dispatch to completion, averaged per period',
    this.fillHeight = false,
  });

  final ResponseTimeFrame frame;
  final ValueChanged<ResponseTimeFrame> onFrameChanged;

  /// Oldest first, the current period last. null = still loading.
  final List<ResponseTimeBucket>? buckets;

  final String subtitle;

  final bool fillHeight;

  /// Shortest the chart area is allowed to get (bars + their labels).
  static const _chartHeight = 150.0;

  @override
  Widget build(BuildContext context) {
    final data = buckets;
    final loading = data == null || data.isEmpty;

    return DashboardSectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Same header metrics as the Station Status card.
          const Padding(
            padding: EdgeInsets.fromLTRB(20, 16, 20, 4),
            child: Text(
              'Average Response Time',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: AppColors.text1,
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 14),
            child: Text(
              subtitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 12, color: AppColors.text2),
            ),
          ),
          const Divider(height: 1, color: AppColors.border),
          if (loading)
            _wrapBody(
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 40),
                child: Center(child: CircularProgressIndicator()),
              ),
            )
          else
            _wrapBody(_content(data)),
        ],
      ),
    );
  }

  /// In [fillHeight] mode the body takes whatever height the header leaves.
  Widget _wrapBody(Widget body) => fillHeight ? Expanded(child: body) : body;

  Widget _content(List<ResponseTimeBucket> data) {
    final chart = _BarChart(buckets: data);

    return Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Fixed height so the card never depends on the button's own
          // intrinsic size; it stretches to the full card width.
          SizedBox(
            height: 36,
            width: double.infinity,
            child: SegmentedButton<ResponseTimeFrame>(
              showSelectedIcon: false,
              expandedInsets: EdgeInsets.zero,
              style: SegmentedButton.styleFrom(
                visualDensity: VisualDensity.compact,
                textStyle: const TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                ),
                selectedBackgroundColor: AppColors.brand,
                selectedForegroundColor: Colors.white,
                foregroundColor: AppColors.text1,
              ),
              segments: [
                for (final f in ResponseTimeFrame.values)
                  ButtonSegment(value: f, label: Text(f.label)),
              ],
              selected: {frame},
              onSelectionChanged: (selection) =>
                  onFrameChanged(selection.first),
            ),
          ),
          const SizedBox(height: 16),
          _Summary(frame: frame, buckets: data),
          const SizedBox(height: 16),
          if (fillHeight)
            Expanded(
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: _chartHeight),
                child: chart,
              ),
            )
          else
            SizedBox(height: _chartHeight, child: chart),
        ],
      ),
    );
  }
}

/// The current period's number, and how it compares with the one before.
class _Summary extends StatelessWidget {
  const _Summary({required this.frame, required this.buckets});

  final ResponseTimeFrame frame;
  final List<ResponseTimeBucket> buckets;

  @override
  Widget build(BuildContext context) {
    final current = buckets.last;
    final previous = buckets.length > 1 ? buckets[buckets.length - 2] : null;

    String? comparison;
    Color comparisonColor = AppColors.text2;

    final now = current.average;
    final before = previous?.average;

    if (now != null && before != null) {
      final delta = now - before;
      final minutes = (delta.inSeconds.abs() / 60).round();

      if (minutes < 1) {
        comparison = 'About the same as the previous period';
      } else {
        final faster = delta.isNegative;

        comparison = '${faster ? 'Down' : 'Up'} ${formatResponseTime(
          Duration(minutes: minutes),
        )} from the previous period';
        // Faster is better.
        comparisonColor =
            faster ? const Color(0xFF15803D) : AppColors.priorityHigh;
      }
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          frame.currentLabel,
          style: const TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: AppColors.text2,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          formatResponseTime(current.average),
          style: const TextStyle(
            fontSize: 30,
            fontWeight: FontWeight.w800,
            color: AppColors.text1,
            letterSpacing: -0.6,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          current.count == 0
              ? 'No completed responses yet'
              : 'From ${current.count} completed '
                  '${current.count == 1 ? 'response' : 'responses'}',
          style: const TextStyle(fontSize: 12, color: AppColors.text2),
        ),
        if (comparison != null) ...[
          const SizedBox(height: 6),
          Text(
            comparison,
            softWrap: true,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: comparisonColor,
            ),
          ),
        ],
      ],
    );
  }
}

/// Bars share whatever height the parent gives them (a fixed box, or the
/// stretched remainder of the card), so there is no LayoutBuilder here and the
/// card can sit inside an `IntrinsicHeight`.
class _BarChart extends StatelessWidget {
  const _BarChart({required this.buckets});

  final List<ResponseTimeBucket> buckets;

  /// "14m", "1h05m", "<1m" for the label above a bar.
  static String _compact(Duration d) {
    final minutes = (d.inSeconds / 60).round();

    if (minutes < 1) return '<1m';
    if (minutes < 60) return '${minutes}m';

    return '${minutes ~/ 60}h${(minutes % 60).toString().padLeft(2, '0')}m';
  }

  @override
  Widget build(BuildContext context) {
    final longest = buckets
        .map((b) => b.average?.inSeconds ?? 0)
        .fold<int>(0, (a, b) => b > a ? b : a);

    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < buckets.length; i++)
          Expanded(
            child: _Bar(
              bucket: buckets[i],
              isCurrent: i == buckets.length - 1,
              fraction: longest == 0
                  ? 0
                  : (buckets[i].average?.inSeconds ?? 0) / longest,
              valueLabel: buckets[i].average == null
                  ? '-'
                  : _compact(buckets[i].average!),
            ),
          ),
      ],
    );
  }
}

class _Bar extends StatelessWidget {
  const _Bar({
    required this.bucket,
    required this.isCurrent,
    required this.fraction,
    required this.valueLabel,
  });

  final ResponseTimeBucket bucket;
  final bool isCurrent;
  final double fraction;
  final String valueLabel;

  @override
  Widget build(BuildContext context) {
    final empty = bucket.average == null;
    final color = empty
        ? AppColors.border
        : (isCurrent ? AppColors.brand : AppColors.brandWith(0.35));

    final tooltip = empty
        ? '${bucket.description}\nNo completed responses'
        : '${bucket.description}\n${formatResponseTime(bucket.average)} average'
            ' from ${bucket.count} '
            '${bucket.count == 1 ? 'response' : 'responses'}';

    // The Per Month frame has 12 bars: in a half-width card their labels are
    // squeezed, so they scale down instead of wrapping or overflowing.
    Widget label(String text, TextStyle style) => FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(text, maxLines: 1, style: style),
        );

    return Tooltip(
      message: tooltip,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 2),
        child: Column(
          children: [
            label(
              valueLabel,
              TextStyle(
                fontSize: 11.5,
                fontWeight: isCurrent ? FontWeight.w800 : FontWeight.w600,
                color: empty ? AppColors.text3 : AppColors.text1,
              ),
            ),
            const SizedBox(height: 4),
            Expanded(
              child: Align(
                alignment: Alignment.bottomCenter,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 44),
                  child: empty
                      // A thin stub for an empty period, so the axis never
                      // has gaps.
                      ? Container(height: 3, color: color)
                      // At least a sliver for a very short average.
                      : FractionallySizedBox(
                          heightFactor: fraction.clamp(0.04, 1.0).toDouble(),
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: color,
                              borderRadius: const BorderRadius.vertical(
                                top: Radius.circular(5),
                              ),
                            ),
                            child: const SizedBox.expand(),
                          ),
                        ),
                ),
              ),
            ),
            const SizedBox(height: 6),
            label(
              bucket.label,
              TextStyle(
                fontSize: 11,
                fontWeight: isCurrent ? FontWeight.w700 : FontWeight.w500,
                color: isCurrent ? AppColors.text1 : AppColors.text2,
              ),
            ),
          ],
        ),
      ),
    );
  }
}