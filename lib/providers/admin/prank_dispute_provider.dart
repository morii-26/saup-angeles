import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/models/admin/prank_dispute_model.dart';
import '/repositories/admin/firestore_prank_dispute_repository.dart';

final prankDisputeRepositoryProvider =
    Provider<FirestorePrankDisputeRepository>((ref) {
  return FirestorePrankDisputeRepository();
});

/// Live list of prank disputes (pending first).
final prankDisputesProvider =
    StreamProvider.autoDispose<List<PrankDispute>>((ref) {
  return ref.watch(prankDisputeRepositoryProvider).watchDisputes();
});
