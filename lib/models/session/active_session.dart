import 'package:cloud_firestore/cloud_firestore.dart';

/// The one session currently allowed to use an account: `sessions/{uid}`, the
/// same collection and field names the mobile app uses (`sessionId`,
/// `platform`, `updatedAt`). The Dart names below are kept for readability.
///
/// Written by whichever browser signed in last; every other browser signed in
/// to the same account compares its own session ID against this one and signs
/// itself out when they differ.
class ActiveSession {
  final String activeSessionId;

  /// Null while the server timestamp is still pending (our own just-made
  /// write, before the server has acknowledged it).
  final DateTime? lastLoginAt;

  final String clientPlatform;

  /// True when this snapshot came from the local cache instead of the server.
  /// A cached value can be stale, so it must never be used to sign anyone out.
  final bool isFromCache;

  const ActiveSession({
    required this.activeSessionId,
    required this.clientPlatform,
    this.lastLoginAt,
    this.isFromCache = false,
  });

  /// Null for a missing or malformed document.
  static ActiveSession? fromMap(
    Map<String, dynamic>? data, {
    bool isFromCache = false,
  }) {
    final id = data?['sessionId'];
    if (id is! String || id.isEmpty) return null;

    final at = data?['updatedAt'];

    return ActiveSession(
      activeSessionId: id,
      clientPlatform: (data?['platform'] as String?) ?? 'unknown',
      lastLoginAt: at is Timestamp ? at.toDate() : null,
      isFromCache: isFromCache,
    );
  }
}
