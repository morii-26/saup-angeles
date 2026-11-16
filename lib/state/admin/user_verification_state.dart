enum VerificationFilter { all, pending, verified, rejected }

class UserVerificationState {
  final VerificationFilter filter;
  final String query;

  /// UIDs with a verification change in flight (disables their buttons).
  final Set<String> updating;

  const UserVerificationState({
    this.filter = VerificationFilter.pending,
    this.query = '',
    this.updating = const {},
  });

  UserVerificationState copyWith({
    VerificationFilter? filter,
    String? query,
    Set<String>? updating,
  }) {
    return UserVerificationState(
      filter: filter ?? this.filter,
      query: query ?? this.query,
      updating: updating ?? this.updating,
    );
  }
}
