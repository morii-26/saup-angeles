import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/models/admin/admin_privilege.dart';
import '/models/admin/sub_admin_account_model.dart';
import '/providers/admin/sub_admin_provider.dart';
import '/state/admin/sub_admin_state.dart';

/// What happened to a removal, for the view to word.
class RemoveSubAdminOutcome {
  final bool success;

  /// False when the account is gone but its login could only be disabled.
  final bool loginDeleted;
  final String? message;

  const RemoveSubAdminOutcome.removed({required this.loginDeleted})
      : success = true,
        message = null;

  const RemoveSubAdminOutcome.failed(this.message)
      : success = false,
        loginDeleted = true;
}

/// What happened to a resend, for the view to word.
class ResendOutcome {
  final ResendCredentialsResult? result;
  final String? message;

  const ResendOutcome.done(ResendCredentialsResult this.result)
      : message = null;

  const ResendOutcome.failed(this.message) : result = null;

  bool get success => result != null;
}

class SubAdminViewModel extends Notifier<SubAdminState> {
  @override
  SubAdminState build() => const SubAdminState();

  void clearError() {
    state = state.copyWith(errorMessage: null);
  }

  /// Returns the result on success, or null after setting [errorMessage].
  Future<CreateSubAdminResult?> createSubAdmin(NewSubAdminInput input) async {
    state = state.copyWith(isCreating: true, errorMessage: null);

    try {
      final result =
          await ref.read(subAdminRepositoryProvider).createSubAdmin(input);

      state = state.copyWith(isCreating: false);

      return result;
    } on FirebaseFunctionsException catch (e) {
      state = state.copyWith(
        isCreating: false,
        errorMessage: _message(e, 'create the account'),
      );

      return null;
    } catch (_) {
      state = state.copyWith(
        isCreating: false,
        errorMessage: 'Could not create the account. Check your connection '
            'and try again.',
      );

      return null;
    }
  }

  /// Saves [privileges] for [account]. Returns null on success, or the
  /// message to show.
  Future<String?> updatePrivileges(
    SubAdminAccount account,
    Set<AdminPrivilege> privileges,
  ) async {
    if (state.busyUids.contains(account.uid)) {
      return 'This account is already being updated.';
    }

    state = state.copyWith(busyUids: {...state.busyUids, account.uid});

    try {
      await ref
          .read(subAdminRepositoryProvider)
          .updatePrivileges(account.uid, privileges);

      return null;
    } on FirebaseFunctionsException catch (e) {
      return _message(e, 'change the privileges');
    } catch (_) {
      return 'Could not save the privileges. Check your connection and try '
          'again.';
    } finally {
      if (ref.mounted) {
        state = state.copyWith(
          busyUids: {...state.busyUids}..remove(account.uid),
        );
      }
    }
  }

  /// Emails [account] a new first password. Only possible until they sign in.
  Future<ResendOutcome> resendCredentials(SubAdminAccount account) async {
    if (state.busyUids.contains(account.uid)) {
      return const ResendOutcome.failed(
        'This account is already being updated.',
      );
    }

    state = state.copyWith(busyUids: {...state.busyUids, account.uid});

    try {
      final result =
          await ref.read(subAdminRepositoryProvider).resendCredentials(
                account.uid,
              );

      return ResendOutcome.done(result);
    } on FirebaseFunctionsException catch (e) {
      return ResendOutcome.failed(_message(e, 'resend the sign-in email'));
    } catch (_) {
      return const ResendOutcome.failed(
        'Could not resend the email. Check your connection and try again.',
      );
    } finally {
      if (ref.mounted) {
        state = state.copyWith(
          busyUids: {...state.busyUids}..remove(account.uid),
        );
      }
    }
  }

  /// Removes [account]. The list is a live stream, so the row disappears on
  /// its own.
  Future<RemoveSubAdminOutcome> removeSubAdmin(SubAdminAccount account) async {
    if (state.busyUids.contains(account.uid)) {
      return const RemoveSubAdminOutcome.failed(
        'This account is already being updated.',
      );
    }

    state = state.copyWith(busyUids: {...state.busyUids, account.uid});

    try {
      final loginDeleted =
          await ref.read(subAdminRepositoryProvider).removeSubAdmin(
                account.uid,
              );

      return RemoveSubAdminOutcome.removed(loginDeleted: loginDeleted);
    } on FirebaseFunctionsException catch (e) {
      return RemoveSubAdminOutcome.failed(_message(e, 'remove the account'));
    } catch (_) {
      return const RemoveSubAdminOutcome.failed(
        'Could not remove the account. Check your connection and try again.',
      );
    } finally {
      if (ref.mounted) {
        state = state.copyWith(
          busyUids: {...state.busyUids}..remove(account.uid),
        );
      }
    }
  }

  String _message(FirebaseFunctionsException e, String action) {
    switch (e.code) {
      case 'already-exists':
        return 'A Super Admin account with this email already exists.';
      case 'permission-denied':
        return 'Only the primary Super Admin can manage sub-role accounts.';
      case 'unauthenticated':
        return 'Your session expired. Sign in again.';
      case 'unavailable':
      case 'deadline-exceeded':
        return 'The server could not be reached. Try again.';
      case 'failed-precondition':
      case 'resource-exhausted':
        // Our own wording from the server ("already signed in", "wait a
        // minute"): safe and useful to show.
        return e.message ?? 'Failed to $action.';
      case 'not-found':
        return e.message ?? 'The server function is not deployed.';
      default:
        // invalid-argument messages come from our own validation and are
        // safe to show.
        return e.message ?? 'Failed to $action.';
    }
  }
}
