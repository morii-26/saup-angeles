import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/services/auth/login_guard_service.dart';
import '/utils/login_lockout.dart';

final loginGuardServiceProvider = Provider<LoginGuardService>(
  (ref) => LoginGuardService(),
);

/// Whether sign-in is locked, and until when.
///
/// Uses the plain device clock on purpose, like the other short security
/// timers: only elapsed time matters, so a custom app clock must never be
/// able to shorten (or stretch) a lockout.
@immutable
class LoginLockState {
  const LoginLockState({this.lockedUntil});

  final DateTime? lockedUntil;

  bool get isLocked {
    final until = lockedUntil;

    return until != null && DateTime.now().isBefore(until);
  }

  int get secondsLeft {
    final until = lockedUntil;

    if (until == null) return 0;

    final seconds = (until.difference(DateTime.now()).inMilliseconds / 1000);

    return seconds <= 0 ? 0 : seconds.ceil();
  }

  @override
  bool operator ==(Object other) =>
      other is LoginLockState && other.lockedUntil == lockedUntil;

  @override
  int get hashCode => lockedUntil.hashCode;
}

/// Brake on guessing passwords. The server holds the real counters (per
/// account + address, per account, and per address, with growing waits). This
/// controller asks it before each try, reports each wrong password, and keeps
/// the lock the sign-in page counts down.
///
/// If the server cannot be reached the try goes ahead (Firebase Auth still
/// throttles on its own) and a local counter with the same schedule applies,
/// so guessing is never completely free.
class LoginGuardController extends Notifier<LoginLockState> {
  /// Only used while the server is unreachable.
  int _localFailures = 0;

  LoginGuardService get _service => ref.read(loginGuardServiceProvider);

  @override
  LoginLockState build() => const LoginLockState();

  /// Seconds to wait before [identifier] may try (0 = go ahead).
  Future<int> beforeAttempt(String identifier) async {
    if (state.isLocked) return state.secondsLeft;

    final gate = await _service.check(identifier);

    if (gate == null) return 0;

    return _apply(gate);
  }

  /// Records a wrong password. Returns the wait that now applies (0 = none).
  Future<int> afterFailure(String identifier) async {
    final gate = await _service.reportFailure(identifier);

    if (gate == null) {
      _localFailures++;

      final seconds = localLockSeconds(_localFailures);

      if (seconds > 0) _lockFor(seconds);

      return seconds;
    }

    return _apply(gate);
  }

  /// A real sign-in succeeded: forget this person's failed attempts.
  void afterSuccess() {
    _localFailures = 0;
    state = const LoginLockState();

    unawaited(_service.clear());
  }

  int _apply(LoginGate gate) {
    if (gate.allowed) {
      _localFailures = 0;

      if (state.lockedUntil != null) state = const LoginLockState();

      return 0;
    }

    final seconds = gate.retryAfterSeconds < 1 ? 1 : gate.retryAfterSeconds;

    _lockFor(seconds);

    return seconds;
  }

  void _lockFor(int seconds) {
    state = LoginLockState(
      lockedUntil: DateTime.now().add(Duration(seconds: seconds)),
    );
  }
}

final loginGuardProvider =
    NotifierProvider<LoginGuardController, LoginLockState>(
  LoginGuardController.new,
);
