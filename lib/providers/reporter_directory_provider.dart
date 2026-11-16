import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/models/reporter_match.dart';
import '/viewmodels/reports_viewmodel.dart' show reporterRepositoryProvider;

/// Every reporter account (ID, name, contact number, review state), kept
/// live from Firestore for the Log SMS Report autocomplete. Started the first
/// time something listens to it and kept for the session; if it errors (for
/// example offline) the form falls back to a server prefix search.
final reporterDirectoryProvider = StreamProvider<List<ReporterMatch>>((ref) {
  return ref.watch(reporterRepositoryProvider).watchReporterDirectory();
});
