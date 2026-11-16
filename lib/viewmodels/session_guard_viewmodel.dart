import 'dart:async';
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/models/session/active_session.dart';
import '/providers/auth_provider.dart';
import '/providers/session_provider.dart';
import '/services/session/session_id_store.dart';
import '/state/session_guard_state.dart';

/// Single-session enforcement for one browser.
///
/// Sign-in: [beginSignIn] -> Firebase sign-in -> [claim] -> [endSignIn].
/// Reload:  [restore] reads the ID saved by [claim].
/// Live:    [onRemoteSession] compares the Firestore ID with ours and signs
///          this browser out when another browser has taken over.
class SessionGuardViewModel extends Notifier<SessionGuardState> {
  bool _signingIn = false;
  bool _revoking = false;
  String? _uid;

  @override
  SessionGuardState build() => const SessionGuardState();

  /// A sign-in is running: Firebase may announce the new user (and the app
  /// start loading their profile) before [claim] has finished, and that must
  /// not be mistaken for a reload with no session.
  bool get isSigningIn => _signingIn;

  void beginSignIn() => _signingIn = true;

  void endSignIn() => _signingIn = false;

  /// Generates a new session ID, makes it the account's active session in
  /// Firestore (signing out any browser that held it before), and remembers
  /// it here. Throws if Firestore refuses the write.
  ///
  /// The ID is remembered only AFTER the write succeeds: until then Firestore
  /// still holds the previous browser's ID, and comparing that with ours
  /// would sign this browser out of its own sign-in.
  Future<void> claim(String uid) async {
    final sessionId = generateSessionId();

    await ref
        .read(sessionRepositoryProvider)
        .claim(uid: uid, sessionId: sessionId);

    writeStoredSessionId(uid, sessionId);

    _uid = uid;
    _revoking = false;
    state = SessionGuardState(sessionId: sessionId);
  }

  /// For a sign-in restored by a page reload: picks the saved session ID back
  /// up. Returns false when there is none, in which case this browser cannot
  /// prove it is the active session and the caller must sign it out.
  bool restore(String uid) {
    if (state.sessionId != null) return true;

    final stored = readStoredSessionId(uid);
    if (stored == null || stored.isEmpty) return false;

    _uid = uid;
    state = SessionGuardState(sessionId: stored);

    return true;
  }

  /// Forgets this browser's session (sign-out, or the account is gone).
  void clearLocal() {
    final uid = _uid;
    if (uid != null) clearStoredSessionId(uid);

    _uid = null;
    _revoking = false;
    state = const SessionGuardState();
  }

  /// Called with every server snapshot of `sessions/{uid}`.
  void onRemoteSession(ActiveSession remote) {
    final local = state.sessionId;

    // Not claimed yet (mid sign-in): Firestore still holds the previous
    // browser's ID, so there is nothing to compare.
    if (local == null) return;

    if (remote.activeSessionId == local) return;

    // Several snapshots can arrive before sign-out finishes.
    if (_revoking) return;
    _revoking = true;

    unawaited(ref.read(authProvider.notifier).revokeSession(replacedBy: remote));
  }

  /// 128 random bits from the browser's secure generator, as 32 hex digits.
  static String generateSessionId() {
    final random = Random.secure();
    final bytes = List<int>.generate(16, (_) => random.nextInt(256));

    return bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  }
}
