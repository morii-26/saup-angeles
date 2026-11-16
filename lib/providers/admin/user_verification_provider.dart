import 'package:firebase_storage/firebase_storage.dart';
import '/providers/clock_provider.dart';
import '/services/clock/app_clock.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/models/admin/citizen_user_model.dart';
import '/repositories/admin/firestore_user_verification_repository.dart';
import '/repositories/admin/user_verification_repository.dart';
import '/state/admin/user_verification_state.dart';
import '/viewmodels/admin/user_verification_viewmodel.dart';

final userVerificationRepositoryProvider =
    Provider<UserVerificationRepository>((ref) {
  return FirestoreUserVerificationRepository();
});

final citizenUsersProvider = StreamProvider<List<CitizenUser>>((ref) {
  return ref.watch(userVerificationRepositoryProvider).watchUsers();
});

final userVerificationProvider =
    NotifierProvider<UserVerificationViewModel, UserVerificationState>(
  UserVerificationViewModel.new,
);

/// The verification queue: only accounts that finished setting up their
/// profile (`isSetup == true`). Accounts with `isSetup` false, null or
/// missing are hidden, so admins only review complete profiles.
///
/// Filtered here rather than in [citizenUsersProvider] on purpose: that
/// stream is also used to look up reporter names for reports and dialogs,
/// which must still find users who have not finished setup.
final verificationQueueUsersProvider =
    Provider<AsyncValue<List<CitizenUser>>>((ref) {
  return ref
      .watch(citizenUsersProvider)
      .whenData((all) => all.where((u) => u.isSetup).toList());
});

/// How many accounts are waiting for a decision. The badge on the User
/// Verification tab and the "Pending" chip both show this, so they always
/// agree. Zero while the list is still loading.
final pendingVerificationCountProvider = Provider<int>((ref) {
  final users = ref.watch(verificationQueueUsersProvider).value;

  return users?.where((u) => u.isPending).length ?? 0;
});

/// "Now", refreshed every minute, so waiting times and their colours keep
/// moving while the screen sits open.
final waitingClockProvider = StreamProvider.autoDispose<DateTime>((ref) async* {
  // Restart straight away when the person changes the app clock.
  ref.watch(clockRevisionProvider);

  yield AppClock.now();

  yield* Stream.periodic(const Duration(minutes: 1), (_) => AppClock.now());
});

/// Pending accounts first, the longest-waiting at the top, so the oldest
/// request is always the first row. Everything else keeps its incoming order
/// (newest registration first). Accounts with no date sink to the end of the
/// pending group.
List<CitizenUser> _oldestPendingFirst(List<CitizenUser> rows) {
  final pending = rows.where((u) => u.isPending).toList()
    ..sort((a, b) {
      final x = a.waitingSince, y = b.waitingSince;

      if (x == null && y == null) return a.uid.compareTo(b.uid);
      if (x == null) return 1;
      if (y == null) return -1;

      final byTime = x.compareTo(y);

      return byTime != 0 ? byTime : a.uid.compareTo(b.uid);
    });

  return [...pending, ...rows.where((u) => !u.isPending)];
}

/// Queue users after the status filter and search box are applied, oldest
/// pending request first.
final filteredCitizenUsersProvider =
    Provider<AsyncValue<List<CitizenUser>>>((ref) {
  final users = ref.watch(verificationQueueUsersProvider);
  final s = ref.watch(userVerificationProvider);
  final q = s.query.trim().toLowerCase();

  return users.whenData(
    (all) => _oldestPendingFirst(all.where((u) {
      switch (s.filter) {
        case VerificationFilter.pending:
          if (u.isVerified || u.isRejected) return false;
        case VerificationFilter.verified:
          if (!u.isVerified) return false;
        case VerificationFilter.rejected:
          if (!u.isRejected) return false;
        case VerificationFilter.all:
          break;
      }

      if (q.isEmpty) return true;

      return u.fullName.toLowerCase().contains(q) ||
          u.email.toLowerCase().contains(q) ||
          u.phone.toLowerCase().contains(q) ||
          u.uid.toLowerCase().contains(q);
    }).toList()),
  );
});

/// Turns a stored document reference into something an <img> can load.
/// https URLs pass through; gs:// URLs and plain Storage paths are exchanged
/// for a download URL (needs Storage read access for the Super Admin).
final credentialUrlProvider =
    FutureProvider.autoDispose.family<String, String>((ref, source) async {
  if (source.startsWith('http://') || source.startsWith('https://')) {
    return source;
  }

  final storage = FirebaseStorage.instance;
  final ref0 = source.startsWith('gs://')
      ? storage.refFromURL(source)
      : storage.ref(source);

  return ref0.getDownloadURL();
});