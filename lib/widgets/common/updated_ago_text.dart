import 'dart:async';

import 'package:flutter/material.dart';

import '/services/clock/app_clock.dart';
import '/utils/app_colors.dart';
import '/utils/relative_time.dart';

/// "Updated 1 minute ago", kept current while it is on screen.
///
/// The label is recomputed every 30 seconds, so a dialog left open does not
/// keep saying "just now" for ten minutes. [time] is whatever the document
/// holds; the current time comes from [AppClock.now] so the label follows the
/// app's own clock, like every other relative time in the dashboards.
class UpdatedAgoText extends StatefulWidget {
  const UpdatedAgoText({super.key, required this.time, this.style});

  final DateTime time;
  final TextStyle? style;

  @override
  State<UpdatedAgoText> createState() => _UpdatedAgoTextState();
}

class _UpdatedAgoTextState extends State<UpdatedAgoText> {
  Timer? _ticker;

  @override
  void initState() {
    super.initState();
    _ticker = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Text(
      updatedAgoLabel(widget.time, AppClock.now()),
      softWrap: true,
      style: widget.style ??
          const TextStyle(fontSize: 14, height: 1.45, color: AppColors.text1),
    );
  }
}
