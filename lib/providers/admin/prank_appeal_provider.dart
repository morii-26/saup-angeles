import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/models/admin/citizen_user_model.dart';
import '/models/report_model.dart';
import '/providers/admin/user_verification_provider.dart';
import '/repositories/admin/firestore_prank_appeal_repository.dart';
import '/repositories/admin/prank_appeal_repository.dart';
import '/state/admin/prank_appeal_state.dart';
import '/viewmodels/admin/prank_appeal_viewmodel.dart';

final prankAppealRepositoryProvider = Provider<PrankAppealRepository>((ref) {
  return FirestorePrankAppealRepository();
});

final prankAppealProvider =
    NotifierProvider<PrankAppealViewModel, PrankAppealState>(
  PrankAppealViewModel.new,
);

/// Accounts locked for prank reports, newest lock first. Built on the same
/// live users stream as User Verification, so a lift (or a dispatcher's
/// un-flag restoring the account) removes the row by itself.
final prankLockedUsersProvider =
    Provider<AsyncValue<List<CitizenUser>>>((ref) {
  return ref.watch(citizenUsersProvider).whenData((all) {
    final locked = all.where((u) => u.prankLocked).toList()
      ..sort((a, b) {
        final left = a.deactivatedAt ?? DateTime.fromMillisecondsSinceEpoch(0);
        final right = b.deactivatedAt ?? DateTime.fromMillisecondsSinceEpoch(0);

        return right.compareTo(left);
      });

    return locked;
  });
});

/// Locked accounts after the search box.
final filteredPrankLockedUsersProvider =
    Provider<AsyncValue<List<CitizenUser>>>((ref) {
  final q = ref.watch(prankAppealProvider.select((s) => s.query))
      .trim()
      .toLowerCase();

  return ref.watch(prankLockedUsersProvider).whenData((all) {
    if (q.isEmpty) return all;

    return all
        .where(
          (u) =>
              u.fullName.toLowerCase().contains(q) ||
              u.email.toLowerCase().contains(q) ||
              u.phone.toLowerCase().contains(q) ||
              u.uid.toLowerCase().contains(q),
        )
        .toList();
  });
});

/// The badge on the Prank Appeals tab.
final prankLockedCountProvider = Provider<int>((ref) {
  return ref.watch(prankLockedUsersProvider).value?.length ?? 0;
});

/// The reports flagged as a prank that one user sent.
final flaggedReportsProvider =
    StreamProvider.family<List<ReportModel>, String>((ref, uid) {
  return ref.watch(prankAppealRepositoryProvider).watchFlaggedReports(uid);
});
