/// Shown when the server refuses to delete the last dispatcher of an agency.
/// The server sends the same sentence; this is only a fallback.
const kLastDispatcherMessage =
    'Cannot delete this dispatcher. An agency must have at least one '
    'active dispatcher.';

/// What the `deleteDispatcher` Cloud Function returns.
class DeleteDispatcherResult {
  /// False when the profile was deleted but the Firebase Auth login could not
  /// be removed, so the Super Admin should remove it in the console.
  final bool authAccountRemoved;

  /// True when the login was kept on purpose: it is also the person's citizen
  /// account (a linked account), so only dashboard access was removed.
  final bool loginKept;

  const DeleteDispatcherResult({
    required this.authAccountRemoved,
    this.loginKept = false,
  });
}

enum DeleteDispatcherStatus { deleted, blockedLastDispatcher, failed }

/// What the ViewModel hands back to the view, so the view can pick between a
/// success SnackBar, the "last dispatcher" dialog, or an error SnackBar.
class DeleteDispatcherOutcome {
  final DeleteDispatcherStatus status;
  final String? message;
  final bool authAccountRemoved;
  final bool loginKept;

  const DeleteDispatcherOutcome.deleted({
    this.authAccountRemoved = true,
    this.loginKept = false,
  })  : status = DeleteDispatcherStatus.deleted,
        message = null;

  const DeleteDispatcherOutcome.blocked(String this.message)
      : status = DeleteDispatcherStatus.blockedLastDispatcher,
        authAccountRemoved = true,
        loginKept = false;

  const DeleteDispatcherOutcome.failed(String this.message)
      : status = DeleteDispatcherStatus.failed,
        authAccountRemoved = true,
        loginKept = false;
}