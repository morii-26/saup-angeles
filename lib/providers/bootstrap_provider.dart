import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/repositories/bootstrap_repository.dart';

final bootstrapRepositoryProvider = Provider<BootstrapRepository>((ref) {
  return BootstrapRepository();
});

/// Does the system still need its first Super Admin? Checked each time the
/// sign-in page opens. If the check fails (offline, function down) the answer
/// is "no": the normal sign-in page, never the registration form.
final bootstrapStatusProvider =
    FutureProvider.autoDispose<BootstrapStatus>((ref) async {
  try {
    return await ref.read(bootstrapRepositoryProvider).getStatus();
  } catch (e) {
    debugPrint('[BOOTSTRAP] status check failed: $e');

    return BootstrapStatus.ready;
  }
});

class SuperAdminRegistrationState {
  final bool isSubmitting;
  final String? errorMessage;

  /// The server accepted it and emailed the login code and password.
  final bool isDone;

  /// Someone registered first: the page should go to the sign-in form.
  final bool alreadySetUp;

  const SuperAdminRegistrationState({
    this.isSubmitting = false,
    this.errorMessage,
    this.isDone = false,
    this.alreadySetUp = false,
  });
}

final superAdminRegistrationProvider = NotifierProvider.autoDispose<
    SuperAdminRegistrationViewModel, SuperAdminRegistrationState>(
  SuperAdminRegistrationViewModel.new,
);

class SuperAdminRegistrationViewModel
    extends Notifier<SuperAdminRegistrationState> {
  @override
  SuperAdminRegistrationState build() => const SuperAdminRegistrationState();

  Future<void> register({
    required String fullName,
    required String email,
    required String contactNumber,
    required String backupEmail,
    String? setupKey,
  }) async {
    // A second tap while the first is running must not register twice.
    if (state.isSubmitting || state.isDone) return;

    state = const SuperAdminRegistrationState(isSubmitting: true);

    try {
      await ref.read(bootstrapRepositoryProvider).registerFirstSuperAdmin(
            fullName: fullName,
            email: email,
            contactNumber: contactNumber,
            backupEmail: backupEmail,
            setupKey: setupKey,
          );

      state = const SuperAdminRegistrationState(isDone: true);
    } on FirebaseFunctionsException catch (e) {
      state = SuperAdminRegistrationState(
        errorMessage: _message(e),
        alreadySetUp: e.code == 'failed-precondition',
      );
    } catch (_) {
      state = const SuperAdminRegistrationState(
        errorMessage: 'Could not reach the server. Check your connection '
            'and try again.',
      );
    }
  }

  /// The server's own wording is written for the form (and never holds a
  /// password or an internal detail), so it is shown as is for these codes.
  String _message(FirebaseFunctionsException e) {
    const safe = {
      'invalid-argument',
      'permission-denied',
      'failed-precondition',
      'aborted',
      'unavailable',
      'resource-exhausted',
    };

    final message = e.message;

    if (safe.contains(e.code) && message != null && message.isNotEmpty) {
      return message;
    }

    return 'Setup failed and nothing was created. Please try again.';
  }
}

// ─── Handing the account to a new Super Admin ───────────────────────────────

enum SuccessionStep { enterEmail, enterCode, done }

class SuccessionState {
  final SuccessionStep step;
  final bool isSubmitting;
  final String? errorMessage;

  const SuccessionState({
    this.step = SuccessionStep.enterEmail,
    this.isSubmitting = false,
    this.errorMessage,
  });
}

final successionProvider =
    NotifierProvider.autoDispose<SuccessionViewModel, SuccessionState>(
  SuccessionViewModel.new,
);

class SuccessionViewModel extends Notifier<SuccessionState> {
  @override
  SuccessionState build() => const SuccessionState();

  /// Emails the code. The server answers the same for any address, so the
  /// screen moves on either way; a wrong address simply never gets a code.
  Future<void> requestCode(String backupEmail) async {
    if (state.isSubmitting) return;

    state = const SuccessionState(isSubmitting: true);

    try {
      await ref.read(bootstrapRepositoryProvider).requestSuccessionCode(
            backupEmail,
          );

      state = const SuccessionState(step: SuccessionStep.enterCode);
    } on FirebaseFunctionsException catch (e) {
      state = SuccessionState(errorMessage: _message(e));
    } catch (_) {
      state = const SuccessionState(
        errorMessage: 'Could not reach the server. Check your connection '
            'and try again.',
      );
    }
  }

  Future<void> complete({
    required String backupEmail,
    required String code,
    required String fullName,
    required String email,
    required String contactNumber,
    required String newBackupEmail,
  }) async {
    if (state.isSubmitting || state.step == SuccessionStep.done) return;

    state = const SuccessionState(
      step: SuccessionStep.enterCode,
      isSubmitting: true,
    );

    try {
      await ref.read(bootstrapRepositoryProvider).completeSuccession(
            backupEmail: backupEmail,
            code: code,
            fullName: fullName,
            email: email,
            contactNumber: contactNumber,
            newBackupEmail: newBackupEmail,
          );

      state = const SuccessionState(step: SuccessionStep.done);
    } on FirebaseFunctionsException catch (e) {
      state = SuccessionState(
        step: SuccessionStep.enterCode,
        errorMessage: _message(e),
      );
    } catch (_) {
      state = const SuccessionState(
        step: SuccessionStep.enterCode,
        errorMessage: 'Could not reach the server. Check your connection '
            'and try again.',
      );
    }
  }

  String _message(FirebaseFunctionsException e) {
    const safe = {
      'invalid-argument',
      'permission-denied',
      'unavailable',
      'resource-exhausted',
    };

    final message = e.message;

    if (safe.contains(e.code) && message != null && message.isNotEmpty) {
      return message;
    }

    return 'Something went wrong and nothing was changed. Please try again.';
  }
}
