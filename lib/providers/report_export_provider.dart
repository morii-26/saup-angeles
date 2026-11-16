import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/state/report_export_state.dart';
import '/viewmodels/report_export_viewmodel.dart';

final reportExportProvider =
    NotifierProvider<ReportExportViewModel, ReportExportState>(
  ReportExportViewModel.new,
);
