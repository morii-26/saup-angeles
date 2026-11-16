import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/models/dispatch_note.dart';
import '/providers/dispatch_note_composer_provider.dart';
import '/utils/app_colors.dart';
import '/utils/snackbar_helper.dart';
import '/widgets/common/dialog_kit.dart';

/// The "add a dispatcher note" box under the notes timeline in the Report
/// Details dialog.
///
/// It is shown for as long as the station's response is open (pending,
/// accepted, dispatched or on scene), not only while assigning a responder.
/// A saved note lands on `responses/{reportID}_{serviceType}.dispatchNotes`;
/// the dialog already watches that response, so the timeline above updates by
/// itself, for every dispatcher of the station and for the responder's app.
class DispatchNoteComposer extends ConsumerStatefulWidget {
  const DispatchNoteComposer({super.key, required this.reportId});

  final String reportId;

  @override
  ConsumerState<DispatchNoteComposer> createState() =>
      _DispatchNoteComposerState();
}

class _DispatchNoteComposerState extends ConsumerState<DispatchNoteComposer> {
  final _controller = TextEditingController();
  final _focusNode = FocusNode();

  @override
  void dispose() {
    _controller.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final text = _controller.text.trim();

    if (text.isEmpty) return;

    final saved = await ref
        .read(dispatchNoteComposerProvider.notifier)
        .submit(reportId: widget.reportId, text: text);

    if (!mounted || !saved) return;

    _controller.clear();
    _focusNode.requestFocus();
    SnackbarHelper.showSuccess(context, 'Note added.');
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(dispatchNoteComposerProvider);
    final error = state.errorMessage;

    // Ctrl+Enter (Cmd+Enter on a Mac) sends; plain Enter is a new line.
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.enter, control: true): _submit,
        const SingleActivator(LogicalKeyboardKey.enter, meta: true): _submit,
      },
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: _controller,
            focusNode: _focusNode,
            enabled: !state.isSubmitting,
            minLines: 2,
            maxLines: 5,
            maxLength: DispatchNote.maxLength,
            textCapitalization: TextCapitalization.sentences,
            onChanged: (_) {
              // Re-enables the button and clears a stale error.
              ref.read(dispatchNoteComposerProvider.notifier).clearError();
              setState(() {});
            },
            decoration: InputDecoration(
              isDense: true,
              alignLabelWithHint: true,
              hintText: 'Add a note for the responder and your team, for '
                  'example a new instruction or an update from the caller.',
              errorText: error,
              errorMaxLines: 3,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
              ),
            ),
          ),
          const SizedBox(height: 4),
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Saved with your name and the time. Notes cannot be '
                  'edited or deleted. Ctrl+Enter sends.',
                  softWrap: true,
                  style: TextStyle(fontSize: 12, color: AppColors.text2),
                ),
              ),
              const SizedBox(width: 12),
              DialogButton(
                label: 'Add Note',
                busyLabel: 'Saving…',
                icon: Icons.send_outlined,
                busy: state.isSubmitting,
                onPressed:
                    _controller.text.trim().isEmpty ? null : _submit,
              ),
            ],
          ),
        ],
      ),
    );
  }
}
