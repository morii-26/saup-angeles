class DispatcherAdminState {
  final bool isCreating;

  /// Dispatcher uids whose deletion is in flight (drives the row spinner and
  /// stops a double click from sending two requests).
  final Set<String> deletingUids;

  final String? errorMessage;

  const DispatcherAdminState({
    this.isCreating = false,
    this.deletingUids = const {},
    this.errorMessage,
  });

  DispatcherAdminState copyWith({
    bool? isCreating,
    Set<String>? deletingUids,
    Object? errorMessage = _noChange,
  }) {
    return DispatcherAdminState(
      isCreating: isCreating ?? this.isCreating,
      deletingUids: deletingUids ?? this.deletingUids,
      errorMessage: identical(errorMessage, _noChange)
          ? this.errorMessage
          : errorMessage as String?,
    );
  }
}

const _noChange = Object();