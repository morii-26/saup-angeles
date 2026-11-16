class PrankAppealState {
  final String query;

  /// UIDs with a lift in flight (disables their button, so a double click
  /// cannot write twice).
  final Set<String> updating;

  const PrankAppealState({this.query = '', this.updating = const {}});

  PrankAppealState copyWith({String? query, Set<String>? updating}) {
    return PrankAppealState(
      query: query ?? this.query,
      updating: updating ?? this.updating,
    );
  }
}
