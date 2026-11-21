import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/models/admin/citizen_user_model.dart';
import '/models/report_model.dart';
import '/providers/admin/user_verification_provider.dart';
import '/repositories/admin/firestore_prank_appeal_repository.dart';
import '/repositories/admin/prank_appeal_repository.dart';
import '/services/clock/app_clock.dart';
import '/state/admin/prank_appeal_state.dart';
import '/viewmodels/admin/prank_appeal_viewmodel.dart';

final prankAppealRepositoryProvider = Provider<PrankAppealRepository>((ref) {
  return FirestorePrankAppealRepository();
});

final prankAppealProvider =
    NotifierProvider<PrankAppealViewModel, PrankAppealState>(
  PrankAppealViewModel.new,
);

/// Accounts banned or suspended for prank reports. Built on the same live
/// users stream as User Verification, so a lift (or a dispatcher's un-flag
/// restoring the account) removes the row by itself. A suspension also ends by
/// itself, with no write to Firestore, so this recomputes at the moment the
/// next one ends and that account's row (and its held reports) drops out.
/// Bans first, then the longest suspension first.
final prankLockedUsersProvider =
    Provider<AsyncValue<List<CitizenUser>>>((ref) {
  final users = ref.watch(citizenUsersProvider);
  final now = AppClock.realNow();

  DateTime? nextEnd;

  for (final u in users.value ?? const <CitizenUser>[]) {
    final until = u.reportingSuspendedUntil;

    if (u.reportingBanned ||
        u.legacyPrankLock ||
        until == null ||
        !until.isAfter(now)) {
      continue;
    }

    if (nextEnd == null || until.isBefore(nextEnd)) nextEnd = until;
  }

  if (nextEnd != null) {
    // Browsers fire a timer longer than ~24 days immediately, so wake up at
    // least hourly; each wake-up just recomputes and reschedules.
    var wait = nextEnd.difference(now) + const Duration(seconds: 1);
    if (wait > const Duration(hours: 1)) wait = const Duration(hours: 1);

    final timer = Timer(wait, ref.invalidateSelf);
    ref.onDispose(timer.cancel);
  }

  return users.whenData((all) {
    final locked = all.where((u) => u.prankLockedAt(now)).toList()
      ..sort((a, b) {
        // Bans and old locks have no end date, so they come first.
        final left = a.reportingBanned || a.reportingSuspendedUntil == null
            ? DateTime.utc(9999)
            : a.reportingSuspendedUntil!;
        final right = b.reportingBanned || b.reportingSuspendedUntil == null
            ? DateTime.utc(9999)
            : b.reportingSuspendedUntil!;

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
              u.phone.toLowerCase().contains(q),
        )
        .toList();
  });
});

/// The badge on the Prank Appeals tab.
final prankLockedCountProvider = Provider<int>((ref) {
  return ref.watch(prankLockedUsersProvider).value?.length ?? 0;
});

/// Every report one suspended user sent (flagged or not), held out of the
/// dispatcher tables for the length of the suspension.
final userReportsProvider =
    StreamProvider.family<List<ReportModel>, String>((ref, uid) {
  return ref.watch(prankAppealRepositoryProvider).watchReportsByUser(uid);
});
