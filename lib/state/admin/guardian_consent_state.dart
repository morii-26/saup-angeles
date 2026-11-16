enum ConsentFilter { all, pending, approved, revoked, limitReached }

class GuardianConsentState {
  final ConsentFilter filter;
  final String query;

  /// UIDs with a reset in flight (disables their button, so a double click
  /// cannot write twice).
  final Set<String> updating;

  const GuardianConsentState({
    this.filter = ConsentFilter.all,
    this.query = '',
    this.updating = const {},
  });

  GuardianConsentState copyWith({
    ConsentFilter? filter,
    String? query,
    Set<String>? updating,
  }) {
    return GuardianConsentState(
      filter: filter ?? this.filter,
      query: query ?? this.query,
      updating: updating ?? this.updating,
    );
  }
}
