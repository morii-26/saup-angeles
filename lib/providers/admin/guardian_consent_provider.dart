import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/enum/consent_status.dart';
import '/models/admin/citizen_user_model.dart';
import '/providers/admin/user_verification_provider.dart';
import '/repositories/admin/firestore_guardian_consent_repository.dart';
import '/repositories/admin/guardian_consent_repository.dart';
import '/state/admin/guardian_consent_state.dart';
import '/viewmodels/admin/guardian_consent_viewmodel.dart';

final guardianConsentRepositoryProvider =
    Provider<GuardianConsentRepository>((ref) {
  return FirestoreGuardianConsentRepository();
});

final guardianConsentProvider =
    NotifierProvider<GuardianConsentViewModel, GuardianConsentState>(
  GuardianConsentViewModel.new,
);

/// Minor accounts: every user whose consent status is not "not required".
/// Built on the same live users stream as User Verification, so statuses and
/// send counts update the moment the external consent process writes them.
final minorUsersProvider = Provider<AsyncValue<List<CitizenUser>>>((ref) {
  return ref
      .watch(citizenUsersProvider)
      .whenData((all) => all.where((u) => u.isMinorAccount).toList());
});

/// Minors after the filter chips and the search box, with the rows that need
/// the admin (send limit reached) first.
final filteredMinorUsersProvider =
    Provider<AsyncValue<List<CitizenUser>>>((ref) {
  final minors = ref.watch(minorUsersProvider);
  final s = ref.watch(guardianConsentProvider);
  final q = s.query.trim().toLowerCase();

  return minors.whenData((all) {
    final rows = all.where((u) {
      final matchesFilter = switch (s.filter) {
        ConsentFilter.all => true,
        ConsentFilter.pending => u.consentStatus == ConsentStatusEnum.pending,
        ConsentFilter.approved => u.consentStatus == ConsentStatusEnum.approved,
        ConsentFilter.revoked => u.consentStatus == ConsentStatusEnum.revoked,
        ConsentFilter.limitReached => u.consentLimitReached,
      };

      if (!matchesFilter) return false;
      if (q.isEmpty) return true;

      return u.fullName.toLowerCase().contains(q) ||
          u.guardianName.toLowerCase().contains(q) ||
          u.guardianContact.toLowerCase().contains(q) ||
          u.uid.toLowerCase().contains(q);
    }).toList();

    // Stable: Dart's sort is not, so split instead of sorting.
    return [
      ...rows.where((u) => u.consentLimitReached),
      ...rows.where((u) => !u.consentLimitReached),
    ];
  });
});

/// Minors whose send limit is used up (the badge/chip count).
final limitReachedCountProvider = Provider<int>((ref) {
  final minors = ref.watch(minorUsersProvider).value;

  return minors?.where((u) => u.consentLimitReached).length ?? 0;
});
