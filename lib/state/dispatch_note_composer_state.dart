/// State of the "add a dispatcher note" box in the Report Details dialog.
///
/// The text itself lives in the box's TextEditingController (so typing never
/// rebuilds the dialog); only the submit lifecycle is state.
class DispatchNoteComposerState {
  final bool isSubmitting;
  final String? errorMessage;

  const DispatchNoteComposerState({
    this.isSubmitting = false,
    this.errorMessage,
  });

  DispatchNoteComposerState copyWith({
    bool? isSubmitting,
    Object? errorMessage = _keep,
  }) {
    return DispatchNoteComposerState(
      isSubmitting: isSubmitting ?? this.isSubmitting,
      errorMessage:
          identical(errorMessage, _keep) ? this.errorMessage : errorMessage as String?,
    );
  }

  static const Object _keep = Object();
}
