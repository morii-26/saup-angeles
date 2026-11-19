import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/models/audit/audit_action.dart';
import '/models/audit/audit_constants.dart';
import '/models/session/active_session.dart';
import '/models/session/session_messages.dart';
import '/providers/audit_provider.dart';
import '/providers/auth_provider.dart';
import '/providers/login_guard_provider.dart';
import '/providers/session_provider.dart';
import '/state/auth_state.dart';
import '/services/auth/auth_exceptions.dart';
import '/utils/login_lockout.dart';
import '/utils/validators.dart';

class AuthViewModel extends Notifier<AuthState> {
  @override
  AuthState build() {
    return const AuthState();
  }

  //--------------------------------------------------------------------------
  // CLEAR USER
  //--------------------------------------------------------------------------

  void clearUser() {
    // Nobody is signed in any more, so this browser holds no session.
    ref.read(sessionGuardProvider.notifier).clearLocal();

    state = const AuthState(isInitialized: true);
  }

  //--------------------------------------------------------------------------
  // PROFILE PHOTO
  //--------------------------------------------------------------------------

  /// Swaps in a new avatar URL on the signed-in user, so everything watching
  /// [currentDispatcherProvider] (sidebar, profile header) redraws.
  void updatePhotoUrl(String photoUrl) {
    final user = state.user;
    if (user == null) return;

    state = state.copyWith(user: user.copyWith(photoURL: photoUrl));
  }

  //--------------------------------------------------------------------------
  // SIGN IN
  //--------------------------------------------------------------------------

  Future<String?> signIn({
    required String email,
    required String password,
  }) async {
    // Second line of defence against a double submit (the page and the button
    // already refuse while loading): a duplicate call must not start another
    // sign-in or claim the session twice.
    if (state.isLoading) {
      return 'A sign-in is already in progress. Please wait a moment.';
    }

    // Never reaches Firebase with input the form would have refused.
    final cleanEmail = email.trim().toLowerCase();

    if (Validators.email(cleanEmail) != null ||
        Validators.loginPassword(password) != null) {
      return 'Enter a valid email address and your password.';
    }

    state = state.copyWith(isLoading: true);

    // Brute-force guard: ask the server BEFORE the password goes anywhere.
    // The answer is the same for any text typed, so it never reveals whether
    // an account exists. If the server cannot be reached the try goes ahead
    // (see LoginGuardController).
    final guard = ref.read(loginGuardProvider.notifier);
    final wait = await guard.beforeAttempt(cleanEmail);

    if (wait > 0) {
      state = const AuthState(isInitialized: true);

      return loginLockedMessage(wait);
    }

    final session = ref.read(sessionGuardProvider.notifier);

    // Firebase announces the new user (and loadCurrentUser() starts) before
    // this method gets to claim the session below. This flag keeps that from
    // being mistaken for a reload that has no session.
    session.beginSignIn();

    try {
      final credential = await ref
          .read(authServiceProvider)
          .signIn(email: cleanEmail, password: password);

      // Web access guard. The dispatch dashboard is for dispatchers and
      // Super Admins only: anyone else (a citizen from the mobile app, or an
      // account with no staff role) is signed straight back out. This runs
      // BEFORE the session is claimed, because `sessions/{uid}` is shared
      // with the mobile app and a citizen must not overwrite their own
      // mobile session just by trying the web login.
      if (!await _isStaffAccount()) {
        await ref.read(authServiceProvider).signOut();
        state = const AuthState(isInitialized: true);

        return kWebAccessDeniedMessage;
      }

      // Make this browser the account's ONE active session. Whoever held it
      // before sees the change and signs itself out. Fails closed: if the
      // claim cannot be made, there is no sign-in.
      try {
        await session.claim(credential.user!.uid);
      } catch (e, st) {
        debugPrint('[SESSION] could not claim the session: $e\n$st');

        await ref.read(authServiceProvider).signOut();
        state = const AuthState(isInitialized: true);

        return 'Unable to start a secure session. Please try again.';
      }

      // Only a real sign-in is audited (not a page reload that restores the
      // session). This runs here, right after Firebase Auth has completed,
      // instead of inside loadCurrentUser(): that method is triggered by
      // the authStateChanges stream, which can fire BEFORE this line, so a
      // flag set here could be read too late and the login was skipped.
      unawaited(_auditSignIn());

      // A real sign-in: forget this person's failed attempts.
      guard.afterSuccess();

      return null;
    } on FirebaseAuthException catch (e) {
      state = const AuthState(isInitialized: true);

      // A refused password counts toward the lockout. When that was the
      // try that triggers it, say so now instead of "incorrect password".
      if (isCredentialFailure(e)) {
        final lockWait = await guard.afterFailure(cleanEmail);

        if (lockWait > 0) return loginLockedMessage(lockWait);
      }

      return signInErrorMessage(e);
    } on AuthProfileException catch (e) {
      state = const AuthState(isInitialized: true);

      return e.message;
    } catch (_) {
      state = const AuthState(isInitialized: true);

      return 'Unable to authenticate your account.';
    } finally {
      session.endSignIn();
    }
  }

  //--------------------------------------------------------------------------
  // SIGN OUT
  //--------------------------------------------------------------------------

  Future<void> signOut() async {
    // Must land BEFORE signing out: the write needs the user's auth token.
    await _auditLogout();

    await ref.read(authServiceProvider).signOut();

    clearUser();
  }

  //--------------------------------------------------------------------------
  // LOAD CURRENT USER
  //--------------------------------------------------------------------------

  Future<void> loadCurrentUser() async {
    state = state.copyWith(isLoading: true);

    try {
      // A Firestore read that never answers must not leave the app on the
      // loading screen: time out and fall into the catch below.
      final user = await ref
          .read(authServiceProvider)
          .getCurrentUser()
          .timeout(const Duration(seconds: 20));

      if (user == null) {
        // Not a dispatcher. A Super Admin has no `dispatcher` document, so
        // check the Super Admin collection before giving up.
        final admin = await ref
            .read(authServiceProvider)
            .getCurrentAdmin()
            .timeout(const Duration(seconds: 20));

        if (admin != null) {
          if (!_hasSession(admin.uid)) {
            await _rejectUnverifiedSession();

            return;
          }

          state = AuthState(isInitialized: true, admin: admin);

          return;
        }

        // Neither a dispatcher nor a Super Admin: a public user whose login
        // was restored (e.g. signed in on this browser before). Sign them out
        // instead of leaving the app waiting on a profile that never comes.
        await _denyWebAccess();

        return;
      }

      if (user.role.toLowerCase() != 'dispatcher') {
        await _denyWebAccess();

        return;
      }

      if (!_hasSession(user.uid)) {
        await _rejectUnverifiedSession();

        return;
      }

      state = state.copyWith(isLoading: false, isInitialized: true, user: user);
    } catch (e, st) {
      // Most often a malformed `dispatcher` document (e.g. an unknown
      // department). Print it: a silent failure here looks like a login that
      // "does nothing".
      debugPrint('[AUTH] loadCurrentUser failed: $e\n$st');
      state = const AuthState(isInitialized: true);
    }
  }

  //--------------------------------------------------------------------------
  // WEB ACCESS (dispatchers and Super Admins only)
  //--------------------------------------------------------------------------

  /// True only for a dispatcher (`dispatcher/{uid}` with role 'dispatcher')
  /// or a Super Admin (`superAdmins/{uid}` with role 'superAdmin').
  ///
  /// Deliberately NOT read from `users/{uid}`: that is the citizens'
  /// collection and the owner can write any field there, so a `role` stored
  /// in it could be set by the very person being checked. The two staff
  /// collections cannot be written by a client (see firestore.rules).
  Future<bool> _isStaffAccount() async {
    final auth = ref.read(authServiceProvider);

    final dispatcher = await auth.getCurrentUser();

    if (dispatcher != null) {
      return dispatcher.role.toLowerCase() == 'dispatcher';
    }

    return await auth.getCurrentAdmin() != null;
  }

  /// Signs out a non-staff login that was found by loadCurrentUser() (a
  /// restored session). During a real sign-in, signIn() reports the error
  /// itself, so no second message is queued.
  Future<void> _denyWebAccess() async {
    final inSignIn = ref.read(sessionGuardProvider.notifier).isSigningIn;

    if (!inSignIn) {
      ref.read(sessionNoticeProvider.notifier).show(kWebAccessDeniedMessage);
    }

    await ref.read(authServiceProvider).signOut();

    state = const AuthState(isInitialized: true);
  }

  //--------------------------------------------------------------------------
  // SINGLE SESSION
  //--------------------------------------------------------------------------

  /// True when this browser may continue as [uid]: a sign-in is in progress
  /// (it claims the session itself), or it holds a session ID from an earlier
  /// sign-in (kept across page reloads).
  bool _hasSession(String uid) {
    final session = ref.read(sessionGuardProvider.notifier);

    return session.isSigningIn || session.restore(uid);
  }

  /// A restored sign-in with no session ID cannot prove it is the account's
  /// active session, so it must sign in again. (This happens once for
  /// browsers that were already signed in when this feature was deployed.)
  Future<void> _rejectUnverifiedSession() async {
    ref.read(sessionNoticeProvider.notifier).show(kSessionMissingMessage);

    await ref.read(authServiceProvider).signOut();

    state = const AuthState(isInitialized: true);
  }

  /// Another browser signed in to this account and became its active session
  /// ([replacedBy]). Records that, signs this browser out, and sends it back
  /// to the sign-in page with an explanation.
  Future<void> revokeSession({required ActiveSession replacedBy}) async {
    final revokedSessionId = ref.read(sessionGuardProvider).sessionId;

    // The sign-in page appears the moment sign-out completes and reads this
    // message when it does, so it has to be set first.
    ref.read(sessionNoticeProvider.notifier).show(kSessionRevokedMessage);

    try {
      // Must land BEFORE signing out: the write needs the user's auth token.
      await _auditSessionRevoked(
        revokedSessionId: revokedSessionId,
        replacedBy: replacedBy,
      );

      await ref.read(authServiceProvider).signOut();
    } catch (e, st) {
      debugPrint('[SESSION] sign-out after revoke failed: $e\n$st');
    } finally {
      // Also clears the saved session ID (see clearUser).
      clearUser();
    }
  }

  //--------------------------------------------------------------------------
  // AUDIT: LOGIN
  //--------------------------------------------------------------------------

  /// Writes the login entry for whoever just signed in. Never throws and
  /// never blocks the sign-in. Accounts are provisioned by a Super Admin, so
  /// a password sign-in can never create a user: `isNewUser` is always false.
  Future<void> _auditSignIn() async {
    try {
      final auth = ref.read(authServiceProvider);
      final audit = ref.read(auditLoggerProvider);

      final dispatcher = await auth.getCurrentUser();

      if (dispatcher != null) {
        // loadCurrentUser() signs out any non-dispatcher; don't log those.
        if (dispatcher.role.toLowerCase() != 'dispatcher') return;

        await audit.log(
          action: AuditAction.dispatcherLogin,
          actorType: AuditActorType.dispatcher,
          actorName: dispatcher.fullName,
          metadata: {
            'department': dispatcher.department.name,
            'isNewUser': false,
          },
        );
        return;
      }

      final admin = await auth.getCurrentAdmin();

      if (admin != null) {
        await audit.log(
          action: AuditAction.superAdminLogin,
          actorType: AuditActorType.superAdmin,
          actorName: admin.fullName,
          metadata: {'isNewUser': false},
        );
      }
    } catch (e, st) {
      debugPrint('[AUDIT] login audit failed: $e\n$st');
    }
  }

  //--------------------------------------------------------------------------
  // AUDIT: SESSION REVOKED
  //--------------------------------------------------------------------------

  /// Writes `auth.session_revoked` for the browser being signed out. Written
  /// by the REVOKED browser (the one whose session ended), once, at the moment
  /// it notices. Bounded and never throws, like the logout entry. Session IDs
  /// are shortened: enough to tell sessions apart in the trail.
  Future<void> _auditSessionRevoked({
    required String? revokedSessionId,
    required ActiveSession replacedBy,
  }) async {
    final user = state.user;
    final admin = state.admin;

    // Profile not loaded yet: the audit rules need to know the role.
    if (user == null && admin == null) return;

    String short(String? id) =>
        id == null ? '' : (id.length <= 8 ? id : id.substring(0, 8));

    try {
      await ref
          .read(auditLoggerProvider)
          .log(
            action: AuditAction.sessionRevoked,
            actorType: user != null
                ? AuditActorType.dispatcher
                : AuditActorType.superAdmin,
            actorName: user?.fullName ?? admin?.fullName,
            metadata: {
              'reason': 'concurrent_login',
              'revokedSessionId': short(revokedSessionId),
              'newSessionId': short(replacedBy.activeSessionId),
              'newSessionPlatform': replacedBy.clientPlatform,
              if (replacedBy.lastLoginAt != null)
                'newSessionAt': replacedBy.lastLoginAt!
                    .toUtc()
                    .toIso8601String(),
              if (user != null) 'department': user.department.name,
            },
          )
          .timeout(const Duration(seconds: 3));
    } catch (_) {
      // Never block the sign-out on the audit write.
    }
  }

  //--------------------------------------------------------------------------
  // AUDIT: LOGOUT
  //--------------------------------------------------------------------------

  /// Writes the logout entry for whoever is signed in. Bounded so a bad
  /// connection can never stop someone from signing out.
  Future<void> _auditLogout() async {
    final user = state.user;
    final admin = state.admin;

    if (user == null && admin == null) return;

    try {
      await ref
          .read(auditLoggerProvider)
          .log(
            action: user != null
                ? AuditAction.dispatcherLogout
                : AuditAction.superAdminLogout,
            actorType: user != null
                ? AuditActorType.dispatcher
                : AuditActorType.superAdmin,
            actorName: user?.fullName ?? admin?.fullName,
            metadata: {
              'isNewUser': false,
              if (user != null) 'department': user.department.name,
            },
          )
          .timeout(const Duration(seconds: 3));
    } catch (_) {
      // Never block sign-out on the audit write.
    }
  }
}