import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/state/dispatch_note_composer_state.dart';
import '/viewmodels/dispatch_note_composer_viewmodel.dart';

/// autoDispose: the submit state is dropped when the dialog closes.
final dispatchNoteComposerProvider = NotifierProvider.autoDispose<
    DispatchNoteComposerViewModel, DispatchNoteComposerState>(
  DispatchNoteComposerViewModel.new,
);
