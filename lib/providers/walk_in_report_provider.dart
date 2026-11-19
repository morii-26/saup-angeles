import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/state/walk_in_report_state.dart';
import '/viewmodels/walk_in_report_viewmodel.dart';

/// The "Log Walk-in Report" form. Auto-disposed: a walk-in is taken with the
/// person standing at the counter, so closing the form (or filing the report)
/// simply starts the next one clean. There is no minimized draft, unlike
/// "Log SMS Report".
final walkInReportProvider =
    NotifierProvider.autoDispose<WalkInReportViewModel, WalkInReportState>(
  WalkInReportViewModel.new,
);
