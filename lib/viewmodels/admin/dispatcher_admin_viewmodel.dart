import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/models/admin/delete_dispatcher_result.dart';
import '/models/admin/dispatcher_account_model.dart';
import '/providers/admin/dispatcher_admin_provider.dart';
import '/state/admin/dispatcher_admin_state.dart';

class DispatcherAdminViewModel extends Notifier<DispatcherAdminState> {
  @override
  DispatcherAdminState build() => const DispatcherAdminState();

  void clearError() {
    state = state.copyWith(errorMessage: null);
  }

  /// Returns the result on success, or null after setting [errorMessage].
  Future<CreateDispatcherResult?> createDispatcher(
    NewDispatcherInput input,
  ) async {
    state = state.copyWith(isCreating: true, errorMessage: null);

    try {
      final result =
          await ref.read(dispatcherAdminRepositoryProvider).createDispatcher(
                input,
              );

      state = state.copyWith(isCreating: false);

      return result;
    } on FirebaseFunctionsException catch (e) {
      state = state.copyWith(isCreating: false, errorMessage: _message(e));
      return null;
    } catch (_) {
      state = state.copyWith(
        isCreating: false,
        errorMessage: 'Could not create the dispatcher. Check your '
            'connection and try again.',
      );
      return null;
    }
  }

  /// Deletes [account]. The agency-minimum rule is enforced by the Cloud
  /// Function inside a transaction; this method only translates the result.
  /// The dispatcher table is a live stream, so the row disappears on its own.
  Future<DeleteDispatcherOutcome> deleteDispatcher(
    DispatcherAccount account,
  ) async {
    final uid = account.uid;

    if (state.deletingUids.contains(uid)) {
      return const DeleteDispatcherOutcome.failed(
        'This dispatcher is already being deleted.',
      );
    }

    state = state.copyWith(
      deletingUids: {...state.deletingUids, uid},
      errorMessage: null,
    );

    try {
      final result =
          await ref.read(dispatcherAdminRepositoryProvider).deleteDispatcher(
                uid,
              );

      return DeleteDispatcherOutcome.deleted(
        authAccountRemoved: result.authAccountRemoved,
        loginKept: result.loginKept,
      );
    } on FirebaseFunctionsException catch (e) {
      // The only failed-precondition the function throws is "last dispatcher".
      if (e.code == 'failed-precondition') {
        return DeleteDispatcherOutcome.blocked(
          e.message ?? kLastDispatcherMessage,
        );
      }

      return DeleteDispatcherOutcome.failed(_deleteMessage(e));
    } catch (_) {
      return const DeleteDispatcherOutcome.failed(
        'Could not delete the dispatcher. Check your connection and try '
        'again.',
      );
    } finally {
      if (ref.mounted) {
        state = state.copyWith(
          deletingUids: {...state.deletingUids}..remove(uid),
        );
      }
    }
  }

  String _deleteMessage(FirebaseFunctionsException e) {
    switch (e.code) {
      case 'permission-denied':
        return 'You are not allowed to delete dispatchers.';
      case 'unauthenticated':
        return 'Your session expired. Sign in again.';
      case 'not-found':
        // Either the dispatcher is already gone or the function is missing.
        return e.message ?? 'The deleteDispatcher function is not deployed.';
      case 'unavailable':
      case 'deadline-exceeded':
        return 'The server could not be reached. Try again.';
      default:
        return e.message ?? 'Failed to delete the dispatcher.';
    }
  }

  String _message(FirebaseFunctionsException e) {
    switch (e.code) {
      case 'already-exists':
        return 'An account with this email already exists.';
      case 'permission-denied':
        return 'You are not allowed to create dispatchers.';
      case 'unauthenticated':
        return 'Your session expired. Sign in again.';
      case 'unavailable':
      case 'deadline-exceeded':
        return 'The server could not be reached. Try again.';
      case 'not-found':
        return 'The createDispatcher function is not deployed.';
      default:
        // invalid-argument messages come from our own validation and are
        // safe to show.
        return e.message ?? 'Failed to create the dispatcher.';
    }
  }
}