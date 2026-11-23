import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/models/admin/prank_dispute_model.dart';
import '/repositories/admin/firestore_prank_dispute_repository.dart';

final prankDisputeRepositoryProvider =
    Provider<FirestorePrankDisputeRepository>((ref) {
  return FirestorePrankDisputeRepository();
});

/// The dispute of one report (`prank_disputes/{reportID}`), live; null when
/// the reporter has not filed one. Used by the Dispatcher's dispute dialog.
final prankDisputeForReportProvider =
    StreamProvider.autoDispose.family<PrankDispute?, String>((ref, reportId) {
  return ref.watch(prankDisputeRepositoryProvider).watchDispute(reportId);
});

/// Live list of prank disputes (pending first).
final prankDisputesProvider =
    StreamProvider.autoDispose<List<PrankDispute>>((ref) {
  return ref.watch(prankDisputeRepositoryProvider).watchDisputes();
});
