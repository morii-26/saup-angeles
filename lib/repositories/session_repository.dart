import '/models/session/active_session.dart';

abstract class SessionRepository {
  /// Makes [sessionId] the account's only active session, replacing whatever
  /// browser held it before. Throws if the write is refused.
  Future<void> claim({required String uid, required String sessionId});

  /// Live view of `sessions/{uid}`. Emits null while the document is
  /// missing or malformed.
  Stream<ActiveSession?> watch(String uid);
}
