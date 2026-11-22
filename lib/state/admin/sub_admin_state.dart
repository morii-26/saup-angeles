class SubAdminState {
  final bool isCreating;

  /// Accounts with a privilege change or a removal in flight (drives the row
  /// spinner and stops a double click from sending two requests).
  final Set<String> busyUids;

  final String? errorMessage;

  const SubAdminState({
    this.isCreating = false,
    this.busyUids = const {},
    this.errorMessage,
  });

  SubAdminState copyWith({
    bool? isCreating,
    Set<String>? busyUids,
    Object? errorMessage = _noChange,
  }) {
    return SubAdminState(
      isCreating: isCreating ?? this.isCreating,
      busyUids: busyUids ?? this.busyUids,
      errorMessage: identical(errorMessage, _noChange)
          ? this.errorMessage
          : errorMessage as String?,
    );
  }
}

const _noChange = Object();
