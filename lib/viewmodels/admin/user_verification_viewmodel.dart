import 'package:firebase_core/firebase_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/models/admin/rejection_decision.dart';
import '/providers/auth_provider.dart';
import '/providers/admin/user_verification_provider.dart';
import '/state/admin/user_verification_state.dart';

class UserVerificationViewModel extends Notifier<UserVerificationState> {
  @override
  UserVerificationState build() => const UserVerificationState();

  void setFilter(VerificationFilter filter) {
    state = state.copyWith(filter: filter);
  }

  void setQuery(String query) {
    state = state.copyWith(query: query);
  }

  /// Returns an error message, or null on success.
  Future<String?> setVerified(String uid, bool isVerified) async {
    final adminUid = ref.read(authProvider).admin?.uid;

    if (adminUid == null) return 'Only a Super Admin can change verification.';

    state = state.copyWith(updating: {...state.updating, uid});

    try {
      await ref.read(userVerificationRepositoryProvider).setVerified(
            uid: uid,
            isVerified: isVerified,
            adminUid: adminUid,
          );

      return null;
    } on FirebaseException catch (e) {
      return switch (e.code) {
        'permission-denied' =>
          'You do not have permission to change verification.',
        'not-found' => 'This user no longer exists.',
        'unavailable' => 'The server could not be reached. Try again.',
        _ => e.message ?? 'Could not update verification.',
      };
    } catch (_) {
      return 'Could not update verification. Try again.';
    } finally {
      if (ref.mounted) {
        state = state.copyWith(updating: {...state.updating}..remove(uid));
      }
    }
  }

  /// Undoes a rejection: the account goes back to pending and the rejection
  /// code, note and resubmission flag are removed and reviewedAt/reviewedBy
  /// are set to null, so the admin can review it again. Returns an error
  /// message, or null on success.
  ///
  /// That is exactly what setVerified(uid, false) writes, so this reuses it
  /// instead of keeping a second copy of the field list.
  Future<String?> revokeRejection(String uid) => setVerified(uid, false);

  /// Rejects the account with a rejection code, note and resubmission flag.
  /// Returns an error message, or null on success.
  Future<String?> rejectUser(String uid, RejectionDecision decision) async {
    final adminUid = ref.read(authProvider).admin?.uid;

    if (adminUid == null) return 'Only a Super Admin can reject verification.';

    if (decision.isMissingRequiredNotes) {
      return 'Please add a note explaining the rejection.';
    }

    state = state.copyWith(updating: {...state.updating, uid});

    try {
      await ref.read(userVerificationRepositoryProvider).rejectUser(
            uid: uid,
            decision: decision,
            adminUid: adminUid,
          );

      return null;
    } on FirebaseException catch (e) {
      return switch (e.code) {
        'permission-denied' => 'You do not have permission to reject users.',
        'not-found' => 'This user no longer exists.',
        'unavailable' => 'The server could not be reached. Try again.',
        _ => e.message ?? 'Could not reject this user.',
      };
    } catch (_) {
      return 'Could not reject this user. Try again.';
    } finally {
      if (ref.mounted) {
        state = state.copyWith(updating: {...state.updating}..remove(uid));
      }
    }
  }
}