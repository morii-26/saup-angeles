import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/providers/auth_provider.dart';

/// A handover of the Super Admin account that the recovery contact has
/// scheduled and the current Super Admin can still cancel.
class PendingHandover {
  final String newFullName;
  final String newEmail;
  final DateTime executeAt;
  final bool executing;

  const PendingHandover({
    required this.newFullName,
    required this.newEmail,
    required this.executeAt,
    required this.executing,
  });

  static PendingHandover? fromMap(Object? raw) {
    if (raw is! Map) return null;

    final executeAtMs = raw['executeAtMs'];

    if (executeAtMs is! num) return null;

    return PendingHandover(
      newFullName: (raw['newFullName'] as String?) ?? '',
      newEmail: (raw['newEmail'] as String?) ?? '',
      executeAt: DateTime.fromMillisecondsSinceEpoch(executeAtMs.toInt()),
      executing: raw['executing'] == true,
    );
  }
}

/// The security fields of the signed-in Super Admin's own document
/// (`superAdmins/{uid}`, which only its owner can read).
class SuperAdminSecurity {
  /// The password emailed at registration has not been replaced yet. The
  /// dashboard stays closed until it is (firestore.rules enforce this too).
  final bool mustChangePassword;

  /// The recovery contact: cannot sign in, can only hand the account over.
  final String? backupEmail;

  final PendingHandover? pendingHandover;

  const SuperAdminSecurity({
    required this.mustChangePassword,
    required this.backupEmail,
    required this.pendingHandover,
  });

  factory SuperAdminSecurity.fromMap(Map<String, dynamic> map) {
    return SuperAdminSecurity(
      mustChangePassword: map['mustChangePassword'] == true,
      backupEmail: map['backupEmail'] as String?,
      pendingHandover: PendingHandover.fromMap(map['pendingSuccession']),
    );
  }
}

/// Live security state of the signed-in Super Admin; null when there is none.
final superAdminSecurityProvider =
    StreamProvider.autoDispose<SuperAdminSecurity?>((ref) {
  final uid = ref.watch(authStateChangesProvider.select((a) => a.value?.uid));

  if (uid == null) return Stream.value(null);

  return FirebaseFirestore.instance
      .collection('superAdmins')
      .doc(uid)
      .snapshots()
      .map((snapshot) {
    final data = snapshot.data();

    return data == null ? null : SuperAdminSecurity.fromMap(data);
  });
});

/// A failure whose message is safe to show.
class SecurityActionException implements Exception {
  final String message;

  const SecurityActionException(this.message);

  @override
  String toString() => message;
}

final superAdminSecurityActionsProvider =
    Provider<SuperAdminSecurityActions>((ref) => SuperAdminSecurityActions());

/// Same password change for a dispatcher: the identical re-authenticate +
/// server-call flow, pointed at the `changeDispatcherPassword` callable. Only
/// [SuperAdminSecurityActions.changePassword] is meant to be used on it.
final dispatcherSecurityActionsProvider = Provider<SuperAdminSecurityActions>(
  (ref) => SuperAdminSecurityActions(
    passwordFunction: 'changeDispatcherPassword',
  ),
);

/// Password and recovery-contact changes. Both first make the person type
/// their CURRENT password again (a fresh sign-in), which the server checks.
class SuperAdminSecurityActions {
  final FirebaseAuth _auth;
  final FirebaseFunctions _functions;

  /// The callable that sets the new password.
  final String _passwordFunction;

  SuperAdminSecurityActions({
    FirebaseAuth? auth,
    FirebaseFunctions? functions,
    String passwordFunction = 'changeSuperAdminPassword',
  })  : _auth = auth ?? FirebaseAuth.instance,
        _functions = functions ?? FirebaseFunctions.instance,
        _passwordFunction = passwordFunction;

  Future<void> changePassword({
    required String currentPassword,
    required String newPassword,
  }) async {
    await _reauthenticate(currentPassword);
    await _call(_passwordFunction, {'newPassword': newPassword});
  }

  Future<void> changeRecoveryContact({
    required String currentPassword,
    required String newBackupEmail,
  }) async {
    await _reauthenticate(currentPassword);
    await _call('changeSuperAdminRecoveryContact', {
      'newBackupEmail': newBackupEmail,
    });
  }

  /// Stops a scheduled handover. Needs no password: stopping is the safe
  /// direction, and it must work even in a hurry.
  Future<void> cancelHandover() => _call('cancelSuperAdminSuccession', {});

  Future<void> _reauthenticate(String currentPassword) async {
    final user = _auth.currentUser;
    final email = user?.email;

    if (user == null || email == null) {
      throw const SecurityActionException('You are signed out. Sign in again.');
    }

    try {
      await user.reauthenticateWithCredential(
        EmailAuthProvider.credential(email: email, password: currentPassword),
      );

      // The server reads the sign-in time from this fresh token.
      await user.getIdToken(true);
    } on FirebaseAuthException catch (e) {
      if (e.code == 'too-many-requests') {
        throw const SecurityActionException(
          'Too many attempts. Wait a few minutes and try again.',
        );
      }

      throw const SecurityActionException(
        'Your current password is incorrect.',
      );
    }
  }

  Future<void> _call(String name, Map<String, dynamic> data) async {
    try {
      await _functions.httpsCallable(name).call(data);
    } on FirebaseFunctionsException catch (e) {
      const safe = {
        'invalid-argument',
        'permission-denied',
        'failed-precondition',
        'resource-exhausted',
        'unauthenticated',
      };

      final message = e.message;

      throw SecurityActionException(
        safe.contains(e.code) && message != null && message.isNotEmpty
            ? message
            : 'Something went wrong and nothing was changed. Try again.',
      );
    } catch (_) {
      throw const SecurityActionException(
        'Could not reach the server. Check your connection and try again.',
      );
    }
  }
}
