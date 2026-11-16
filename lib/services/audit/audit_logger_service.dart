import 'package:cloud_firestore/cloud_firestore.dart';
import '/services/clock/app_clock.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';

import '/models/audit/audit_action.dart';
import '/models/audit/audit_constants.dart';

/// Writes audit entries for things only the browser can see: logins, logouts,
/// PDF exports and manually filed SMS reports. Everything the database can
/// observe itself (dispatch, priority change, responder / service creation,
/// user verification) is logged by Cloud Function triggers instead, where a
/// client cannot tamper with it.
///
/// Logging must never get in the way of the real action, so [log] swallows
/// its own errors (it prints them in debug builds).
///
/// Security: the entry is a plain Firestore create, so the rules for
/// `audit_logs` are what stop a signed-in user forging entries. They require
/// actorId == the caller's UID, source == 'client', a whitelisted action and
/// createdAt == the server's time (see firestore.rules.snippet).
class AuditLoggerService {
  final FirebaseFirestore _firestore;
  final FirebaseAuth _auth;

  AuditLoggerService({FirebaseFirestore? firestore, FirebaseAuth? auth})
      : _firestore = firestore ?? FirebaseFirestore.instance,
        _auth = auth ?? FirebaseAuth.instance;

  /// Records one event. Completes when Firestore has acknowledged the write,
  /// and returns whether it landed (it never throws).
  ///
  /// Don't `await` this on a user-facing path unless you need the write to
  /// land first (sign-out does: the write needs the user's auth token).
  ///
  /// [actorName] is stored in `metadata.actorName` so the log stays readable
  /// after an account is renamed or removed. A caller-supplied
  /// `metadata['clientCreatedAt']` wins; otherwise it is the event time on
  /// this device (ISO-8601 UTC). The same value is also written as the
  /// top-level `clientCreatedAt` field.
  Future<bool> log({
    required AuditAction action,
    required AuditActorType actorType,
    String? actorName,
    String? targetId,
    String? targetType,
    Map<String, dynamic> metadata = const {},
  }) async {
    try {
      final user = _auth.currentUser;

      if (user == null) {
        debugPrint('[AUDIT] skipped ${action.code}: nobody is signed in');
        return false;
      }

      // Make sure a valid ID token is ready before Firestore evaluates the
      // security rules, so a write made right after sign-in is never seen
      // as unauthenticated.
      await user.getIdToken();

      // Auto-ID: a unique, collision-free document ID (the eventId).
      final ref = _firestore.collection('audit_logs').doc();

      final clientCreatedAt = (metadata['clientCreatedAt'] as String?) ??
          AppClock.realNow().toUtc().toIso8601String();

      final data = <String, dynamic>{
        'eventId': ref.id,
        'action': action.code,
        'category': action.category,
        'actorId': user.uid,
        'actorType': actorType.value,
        'authType': _authType(user),
        'source': AuditSource.client,
        'targetId': targetId,
        'targetType': targetType,
        'metadata': {
          if (actorName != null && actorName.isNotEmpty) 'actorName': actorName,
          ...metadata,
          'clientCreatedAt': clientCreatedAt,
        },
        'createdAt': FieldValue.serverTimestamp(),
        'clientCreatedAt': clientCreatedAt,
      };

      try {
        await ref.set(data);
      } on FirebaseException catch (e) {
        // The very first write after sign-in can reach Firestore before the
        // fresh token does. Refresh the token and try exactly once more.
        if (e.code != 'permission-denied' && e.code != 'unauthenticated') {
          rethrow;
        }
        debugPrint('[AUDIT] ${action.code} got ${e.code}; retrying once');
        await user.getIdToken(true);
        await ref.set(data);
      }

      return true;
    } catch (e) {
      debugPrint('[AUDIT] failed to write ${action.code}: $e');
      return false;
    }
  }

  /// How the account signs in: password, phone, custom (custom token), or
  /// the raw provider ID (e.g. google.com).
  String _authType(User user) {
    final ids = user.providerData.map((p) => p.providerId).toList();

    if (ids.contains('password')) return 'password';
    if (ids.contains('phone')) return 'phone';
    if (ids.isEmpty) return user.isAnonymous ? 'unknown' : 'custom';

    return ids.first;
  }
}