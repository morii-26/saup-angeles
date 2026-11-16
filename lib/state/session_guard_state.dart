class SessionGuardState {
  /// This browser's own session ID, or null before it has signed in (or been
  /// recognised after a reload).
  final String? sessionId;

  const SessionGuardState({this.sessionId});
}
