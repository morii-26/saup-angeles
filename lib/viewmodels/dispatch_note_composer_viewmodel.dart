import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/providers/responder_assignment_repository_provider.dart';
import '/repositories/responder_assignment_repository.dart';
import '/state/dispatch_note_composer_state.dart';

/// Adds dispatcher notes to the signed-in dispatcher's response on a report,
/// at any time while that response is open. Separate from the assign flow
/// ([ResponderAssignmentViewModel]) so a note never depends on a dispatch.
class DispatchNoteComposerViewModel extends Notifier<DispatchNoteComposerState> {
  @override
  DispatchNoteComposerState build() => const DispatchNoteComposerState();

  /// Saves [text] as a new note on [reportId]. Returns true when it was
  /// written, so the box can clear itself; on failure the typed text is kept
  /// and [DispatchNoteComposerState.errorMessage] says why.
  Future<bool> submit({required String reportId, required String text}) async {
    if (state.isSubmitting) return false;

    final repository = ref.read(responderAssignmentRepositoryProvider);

    if (repository == null) {
      state = state.copyWith(errorMessage: 'You are not signed in as a dispatcher.');
      return false;
    }

    state = state.copyWith(isSubmitting: true, errorMessage: null);

    try {
      await repository.addDispatchNote(reportId: reportId, text: text);
      state = state.copyWith(isSubmitting: false);
      return true;
    } on DispatchNoteException catch (e) {
      state = state.copyWith(isSubmitting: false, errorMessage: e.message);
      return false;
    } catch (_) {
      state = state.copyWith(
        isSubmitting: false,
        errorMessage: 'Could not save the note. Check your connection and try again.',
      );
      return false;
    }
  }

  void clearError() {
    if (state.errorMessage != null) {
      state = state.copyWith(errorMessage: null);
    }
  }
}
