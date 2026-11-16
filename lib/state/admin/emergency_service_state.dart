class EmergencyServiceState {
  final bool isSaving;
  final String? errorMessage;

  const EmergencyServiceState({this.isSaving = false, this.errorMessage});

  EmergencyServiceState copyWith({
    bool? isSaving,
    Object? errorMessage = _noChange,
  }) {
    return EmergencyServiceState(
      isSaving: isSaving ?? this.isSaving,
      errorMessage: identical(errorMessage, _noChange)
          ? this.errorMessage
          : errorMessage as String?,
    );
  }
}

const _noChange = Object();
