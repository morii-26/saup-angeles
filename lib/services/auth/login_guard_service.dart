import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/foundation.dart';

/// The server's answer to "may this person try to sign in now?".
@immutable
class LoginGate {
  const LoginGate({required this.allowed, this.retryAfterSeconds = 0});

  final bool allowed;

  /// How long to wait when [allowed] is false.
  final int retryAfterSeconds;

  /// Null when the answer is not in the expected shape.
  static LoginGate? fromData(Object? data) {
    if (data is! Map) return null;

    final allowed = data['allowed'];
    final retry = data['retryAfterSeconds'];

    if (allowed is! bool) return null;

    return LoginGate(
      allowed: allowed,
      retryAfterSeconds:
          retry is num ? retry.toInt().clamp(0, 86400).toInt() : 0,
    );
  }
}

/// Talks to the sign-in brute-force guard (functions/login_guard.js).
///
/// Every method is safe to call on a sign-in path: none of them throws. When
/// the server cannot be reached, [check] and [reportFailure] return null and
/// the caller decides what to do (the app lets the try through and applies
/// its own local limit instead, so a network problem never locks dispatchers
/// out of an emergency system).
class LoginGuardService {
  LoginGuardService({FirebaseFunctions? functions})
      : _functions = functions ?? FirebaseFunctions.instance;

  final FirebaseFunctions _functions;

  static const _timeout = Duration(seconds: 8);

  /// May [identifier] try now? Call BEFORE sending the password to Firebase.
  Future<LoginGate?> check(String identifier) =>
      _gate('checkLoginAllowed', identifier);

  /// Records one wrong password for [identifier]. Call AFTER Firebase Auth
  /// refused it.
  Future<LoginGate?> reportFailure(String identifier) =>
      _gate('reportFailedLogin', identifier);

  /// Forgets the signed-in person's failed attempts. Needs a signed-in user.
  Future<void> clear() async {
    try {
      await _functions
          .httpsCallable('clearLoginAttempts')
          .call<Object?>()
          .timeout(_timeout);
    } catch (e) {
      debugPrint('[LOGIN GUARD] clear failed: $e');
    }
  }

  Future<LoginGate?> _gate(String name, String identifier) async {
    try {
      final result = await _functions
          .httpsCallable(name)
          .call<Object?>({'identifier': identifier}).timeout(_timeout);

      return LoginGate.fromData(result.data);
    } catch (e) {
      debugPrint('[LOGIN GUARD] $name unavailable: $e');

      return null;
    }
  }
}
