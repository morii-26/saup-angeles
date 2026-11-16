import '/enum/rejection_code.dart';

/// What the Super Admin chose in the reject dialog.
class RejectionDecision {
  final RejectionCodeEnum code;

  /// Trimmed free-text note; may be empty unless [code] requires notes.
  final String notes;

  /// Whether the user may re-upload their documents and be reviewed again.
  final bool canResubmit;

  const RejectionDecision({
    required this.code,
    required this.notes,
    required this.canResubmit,
  });

  bool get isMissingRequiredNotes => code.requiresNotes && notes.isEmpty;
}