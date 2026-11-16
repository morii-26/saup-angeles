import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/state/ingest_sms_report_state.dart';
import '/viewmodels/ingest_sms_report_viewmodel.dart';

/// The "Log SMS Report" draft. Deliberately NOT auto-disposed: it must
/// survive the dialog closing so a minimized draft can be resumed from the
/// dock. It is reset by the ViewModel when the report is created or the
/// draft is discarded, and when a different dispatcher signs in.
///
/// The draft lives in memory only, so a browser refresh clears it.
final ingestSmsReportProvider =
    NotifierProvider<IngestSmsReportViewModel, IngestSmsReportState>(
  IngestSmsReportViewModel.new,
);
