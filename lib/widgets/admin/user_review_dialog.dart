import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:web/web.dart' as web;

import '/enum/rejection_code.dart';
import '/models/admin/citizen_user_model.dart';
import '/models/admin/rejection_decision.dart';
import '/providers/admin/user_verification_provider.dart';
import '/providers/reporter_verification_provider.dart';
import '/utils/app_colors.dart';
import '/utils/snackbar_helper.dart';
import '/widgets/common/app_dialog.dart';
import '/widgets/common/dialog_kit.dart';
import '/widgets/common/updated_ago_text.dart';
import '/widgets/reports/reporter_avatar.dart';

Future<void> showUserReviewDialog(BuildContext context, CitizenUser user) {
  return showAppDialog<void>(
    context: context,
    builder: (_) => UserReviewDialog(initial: user),
  );
}

class VerificationChip extends StatelessWidget {
  final bool verified;
  final bool rejected;

  const VerificationChip({
    super.key,
    required this.verified,
    this.rejected = false,
  });

  @override
  Widget build(BuildContext context) {
    final color = verified
        ? AppColors.success
        : rejected
            ? AppColors.error
            : AppColors.priorityMedium;
    final label = verified
        ? 'Verified'
        : rejected
            ? 'Rejected'
            : 'Waiting for Review';

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: color,
        ),
      ),
    );
  }
}

/// Asks for confirmation, then returns a rejected account to pending so the
/// admin can review it again. Shared by the table row and the review dialog.
///
/// It does not close the review dialog: that dialog follows the live copy of
/// the user, so once the status is pending again it switches by itself to the
/// Verify Account and Reject buttons.
Future<void> revokeRejectionFlow(
  BuildContext context,
  WidgetRef ref,
  CitizenUser user,
) async {
  final name = user.fullName.isEmpty ? 'This user' : user.fullName;

  final ok = await showConfirmDialog(
    context,
    title: 'Undo this rejection?',
    message: '$name will go back to "Waiting for Review" so you can look at '
        'their documents again.',
    confirmLabel: 'Yes, Undo Rejection',
    cancelLabel: 'No, Keep Rejected',
  );

  if (!ok) return;

  final error =
      await ref.read(userVerificationProvider.notifier).revokeRejection(user.uid);

  if (!context.mounted) return;

  if (error != null) {
    SnackbarHelper.showError(context, error);
    return;
  }

  SnackbarHelper.showSuccess(
    context,
    'Rejection undone. The user is waiting for review again.',
  );
}

class UserReviewDialog extends ConsumerWidget {
  final CitizenUser initial;

  const UserReviewDialog({super.key, required this.initial});

  Future<void> _change(
    BuildContext context,
    WidgetRef ref,
    CitizenUser user,
    bool verify,
  ) async {
    if (!verify) {
      final ok = await showConfirmDialog(
        context,
        title: 'Remove this account\'s verification?',
        message: '${user.fullName.isEmpty ? 'This user' : user.fullName} will '
            'be marked as not verified.',
        confirmLabel: 'Yes, Remove Verification',
        cancelLabel: 'No, Keep Verified',
        tone: DialogTone.warning,
      );

      if (!ok) return;
    }

    final error = await ref
        .read(userVerificationProvider.notifier)
        .setVerified(user.uid, verify);

    if (!context.mounted) return;

    if (error != null) {
      SnackbarHelper.showError(context, error);
      return;
    }

    SnackbarHelper.showSuccess(
      context,
      verify ? 'Account verified.' : 'Verification removed.',
    );
    Navigator.of(context).pop();
  }

  Future<void> _reject(
    BuildContext context,
    WidgetRef ref,
    CitizenUser user,
  ) async {
    final decision = await showRejectReasonDialog(context);

    if (decision == null) return;

    final error = await ref
        .read(userVerificationProvider.notifier)
        .rejectUser(user.uid, decision);

    if (!context.mounted) return;

    if (error != null) {
      SnackbarHelper.showError(context, error);
      return;
    }

    SnackbarHelper.showSuccess(context, 'Account rejected.');
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Re-read the live copy so the status updates while the dialog is open.
    var user = initial;
    for (final u in ref.watch(citizenUsersProvider).value ?? const []) {
      if (u.uid == initial.uid) user = u;
    }

    final busy =
        ref.watch(userVerificationProvider.select((s) => s.updating))
            .contains(user.uid);

    final contact =
        [user.email, user.phone].where((s) => s.isNotEmpty).join('   |   ');

    return AppDialogShell(
      title: user.fullName.isEmpty ? '(No name given)' : user.fullName,
      subtitle: contact.isEmpty ? null : contact,
      icon: Icons.verified_user_outlined,
      iconColor: AppColors.active,
      badges: [
        VerificationChip(
          verified: user.isVerified,
          rejected: user.isRejected,
        ),
      ],
      banner: user.isRejected
          ? Padding(
              padding: const EdgeInsets.all(kDialogPadding),
              child: _RejectionBanner(user: user),
            )
          : null,
      actions: [
        DialogButton.quiet(
          label: 'Close',
          onPressed: () => Navigator.of(context).pop(),
        ),
        if (user.isVerified)
          DialogButton.secondary(
            label: 'Remove Verification',
            icon: Icons.remove_circle_outline,
            tone: DialogTone.danger,
            busy: busy,
            onPressed: () => _change(context, ref, user, false),
          )
        else if (user.isRejected)
          // A rejected account has one action: undo the rejection.
          // Verify and Reject come back once it is waiting again.
          DialogButton(
            label: 'Undo Rejection',
            icon: Icons.undo,
            busy: busy,
            onPressed: () => revokeRejectionFlow(context, ref, user),
          )
        else ...[
          DialogButton.secondary(
            label: 'Reject Account',
            icon: Icons.cancel_outlined,
            tone: DialogTone.danger,
            onPressed: busy ? null : () => _reject(context, ref, user),
          ),
          DialogButton(
            label: 'Verify Account',
            icon: Icons.verified_outlined,
            tone: DialogTone.success,
            busy: busy,
            onPressed: () => _change(context, ref, user, true),
          ),
        ],
      ],
      child: DialogSections(
        children: [
          DialogSection(
            title: 'Profile Photo',
            icon: Icons.account_circle_outlined,
            child: _ProfilePhotoBlock(user: user),
          ),
          DialogSection(
            title: 'Verification Documents',
            description:
                'Check that the name and photo on the documents match this '
                'account. Tap a picture to enlarge it.',
            icon: Icons.badge_outlined,
            child: user.credentials.isEmpty
                ? const DialogCallout(
                    tone: DialogTone.warning,
                    title: 'No documents found',
                    message: 'This account has not uploaded any documents yet.',
                  )
                : Wrap(
                    spacing: 16,
                    runSpacing: 16,
                    children: [
                      for (final doc in user.credentials)
                        _CredentialTile(doc: doc),
                    ],
                  ),
          ),
          // Always shown: it holds the account's Active status.
          DialogSection(
              title: 'Profile Details',
              icon: Icons.person_outline,
              child: DialogFieldGrid(
                children: [
                  DialogField(
                    label: 'Active',
                    valueWidget: _ActiveStatusChip(isActive: user.isActive),
                  ),
                  if (user.idDetailsMatched == false)
                    const DialogField(
                      label: 'ID Details',
                      value: 'Not confirmed against the ID (name / birth date)',
                    ),
                  if (user.possibleDuplicate)
                    const DialogField(
                      label: 'Possible Duplicate',
                      value: 'Another account has the same name and birth date',
                    ),
                  if (user.deactivatedAtLabel != null)
                    DialogField(
                      label: 'Deactivated On',
                      value: user.deactivatedAtLabel!,
                    ),
                  if (user.birthDateLabel != null)
                    DialogField(
                      label: 'Birth Date',
                      value: user.birthDateLabel!,
                    ),
                  if (user.createdAtLabel != null)
                    DialogField(
                      label: 'Account Created',
                      value: user.createdAtLabel!,
                    ),
                  // One field only: the old "Profile Updated At" and
                  // "Updated At" rows both come from this value. Relative
                  // time first (it is what the reviewer wants to know), the
                  // exact time underneath.
                  if (user.updatedAt != null)
                    DialogField(
                      label: 'Profile Updated',
                      valueWidget: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          UpdatedAgoText(time: user.updatedAt!),
                          if (user.updatedAtLabel != null)
                            Text(
                              user.updatedAtLabel!,
                              softWrap: true,
                              style: const TextStyle(
                                fontSize: 12,
                                color: AppColors.text3,
                              ),
                            ),
                        ],
                      ),
                    ),
                  if (user.legalAcceptedAtLabel != null)
                    DialogField(
                      label: 'Legal Terms Accepted',
                      value: user.legalAcceptedAtLabel!,
                    ),
                  if (user.consentLastSentAtLabel != null)
                    DialogField(
                      label: 'Consent Email Last Sent',
                      value: user.consentLastSentAtLabel!,
                    ),
                  for (final e in user.details.entries)
                    if (e.value.trim() != user.uid &&
                        !RegExp(r'(^|\s)(uid|id)$', caseSensitive: false)
                            .hasMatch(e.key.trim()) &&
                        !_isHiddenPrankAuditLabel(e.key))
                      DialogField(label: e.key, value: e.value),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// Prank moderation audit fields that are not shown in the review dialog.
/// Compared by normalized label (letters only, lower case), because the
/// generic details list holds prettified keys such as "Prank Warning At".
const _hiddenPrankAuditLabels = {
  'prankwarningat',
  'prankwarningmessage',
  'prankstrikeresetat',
};

bool _isHiddenPrankAuditLabel(String label) => _hiddenPrankAuditLabels
    .contains(label.toLowerCase().replaceAll(RegExp(r'[^a-z]'), ''));

/// "Active" / "Not Active" pill for the account status. Green when the
/// account can be used, red when it is deactivated.
class _ActiveStatusChip extends StatelessWidget {
  final bool isActive;

  const _ActiveStatusChip({required this.isActive});

  @override
  Widget build(BuildContext context) {
    final color = isActive ? AppColors.success : AppColors.error;

    return Align(
      alignment: Alignment.centerLeft,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(999),
        ),
        child: Text(
          isActive ? 'Active' : 'Not Active',
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: color,
          ),
        ),
      ),
    );
  }
}

/// The account's profile picture.
///
/// Once the account is verified, this is the picture frozen when the Super
/// Admin approved it, so the reporter changing or removing their picture later
/// does not change what this dialog shows. Before approval there is nothing
/// frozen yet, so it is the picture the reporter has now (the one being
/// reviewed).
class _ProfilePhotoBlock extends ConsumerWidget {
  final CitizenUser user;

  const _ProfilePhotoBlock({required this.user});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final approved = user.isVerified
        ? ref.watch(approvedSnapshotProvider(user.uid)).value
        : null;

    // Only a copy that froze its picture replaces the live one.
    final frozen =
        approved != null && approved.hasFrozenPhoto ? approved : null;

    final String caption;

    if (frozen != null) {
      final at = frozen.verifiedAt;
      final when = at == null ? '' : ' on ${DateFormat.yMMMd().format(at)}';

      caption = frozen.photoPath.isEmpty
          ? 'This account had no profile picture when it was verified$when.'
          : 'The picture saved when this account was verified$when. A '
              'later change to the profile picture does not replace it.';
    } else if (user.isVerified) {
      caption = 'No picture was saved when this account was verified, so '
          'this is the current profile picture.';
    } else {
      caption = 'The current profile picture. A copy is saved when the '
          'account is verified.';
    }

    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        ReporterAvatar(
          userID: user.uid,
          name: user.fullName,
          radius: 36,
          snapshot: frozen,
        ),
        const SizedBox(width: 16),
        Expanded(
          child: Text(
            caption,
            softWrap: true,
            style: const TextStyle(
              fontSize: 12.5,
              height: 1.45,
              color: AppColors.text2,
            ),
          ),
        ),
      ],
    );
  }
}

/// Asks the admin why the account is being rejected: a reason category,
/// detailed notes, and whether the user may resubmit. Resolves to the
/// decision, or null when cancelled.
Future<RejectionDecision?> showRejectReasonDialog(BuildContext context) {
  return showAppDialog<RejectionDecision>(
    context: context,
    builder: (_) => const _RejectReasonDialog(),
  );
}

class _RejectReasonDialog extends StatefulWidget {
  const _RejectReasonDialog();

  @override
  State<_RejectReasonDialog> createState() => _RejectReasonDialogState();
}

class _RejectReasonDialogState extends State<_RejectReasonDialog> {
  final _controller = TextEditingController();
  RejectionCodeEnum? _code;

  // Resubmitting is the common outcome (a blurry photo, a typo), so it is
  // on by default; the admin switches it off for e.g. duplicate accounts.
  bool _canResubmit = true;

  String? _codeError;
  String? _notesError;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _confirm() {
    final code = _code;
    final notes = _controller.text.trim();

    if (code == null) {
      setState(() => _codeError = 'Select a reason category.');
      return;
    }

    if (code.requiresNotes && notes.isEmpty) {
      setState(() {
        _notesError = 'Please write a note: this reason has no standard message.';
      });
      return;
    }

    Navigator.of(context).pop(
      RejectionDecision(code: code, notes: notes, canResubmit: _canResubmit),
    );
  }

  @override
  Widget build(BuildContext context) {
    final code = _code;
    final headline = code?.message;

    return AppDialogShell(
      title: 'Reject User Verification',
      subtitle:
          'Tell the user what is wrong so they know what to fix.',
      icon: Icons.cancel_outlined,
      iconColor: AppColors.urgent,
      size: AppDialogSize.standard,
      actions: [
        DialogButton.quiet(
          label: 'Cancel',
          onPressed: () => Navigator.of(context).pop(),
        ),
        DialogButton(
          label: 'Confirm Rejection',
          tone: DialogTone.danger,
          onPressed: _confirm,
        ),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          DropdownButtonFormField<RejectionCodeEnum>(
            isExpanded: true,
            hint: const Text('Select a reason category'),
            decoration: InputDecoration(
              labelText: 'Reason Category',
              errorText: _codeError,
              border: const OutlineInputBorder(),
            ),
            items: [
              for (final c in RejectionCodeEnum.values)
                DropdownMenuItem(
                  value: c,
                  child: Text(c.label, softWrap: true),
                ),
            ],
            onChanged: (value) => setState(() {
              _code = value;
              _codeError = null;
              _notesError = null;
            }),
          ),
          if (code != null) ...[
            const SizedBox(height: 8),
            Text(
              headline == null
                  ? 'There is no standard message for this reason: the user '
                      'will only see your note.'
                  : 'The user will see: "$headline"',
              softWrap: true,
              style: const TextStyle(
                fontSize: 13,
                height: 1.4,
                color: AppColors.text2,
              ),
            ),
          ],
          const SizedBox(height: 20),
          TextField(
            controller: _controller,
            minLines: 3,
            maxLines: 5,
            maxLength: 500,
            textInputAction: TextInputAction.newline,
            onChanged: (_) {
              if (_notesError != null) setState(() => _notesError = null);
            },
            decoration: InputDecoration(
              labelText: (code?.requiresNotes ?? false)
                  ? 'Notes for the User (Required)'
                  : 'Notes for the User (Optional)',
              hintText: 'Explain what the user needs to fix',
              errorText: _notesError,
              alignLabelWithHint: true,
              border: const OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 8),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text(
              'Let the User Try Again',
              style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600),
            ),
            subtitle: Text(
              _canResubmit
                  ? 'They can upload new documents and be reviewed again.'
                  : 'They will not be able to send documents again.',
              softWrap: true,
              style: const TextStyle(fontSize: 13),
            ),
            value: _canResubmit,
            onChanged: (value) => setState(() => _canResubmit = value),
          ),
        ],
      ),
    );
  }
}

class _RejectionBanner extends StatelessWidget {
  final CitizenUser user;

  const _RejectionBanner({required this.user});

  @override
  Widget build(BuildContext context) {
    // e.g. " on Oct 12, 2026 - 3:45 PM"
    final reviewed = user.reviewedAtLabel;
    final when = reviewed == null ? '' : ' on $reviewed';

    final code = user.rejectionCode;
    final reason = user.rejectionReason;

    final resubmit = code == null
        ? ''
        : (user.canResubmit
            ? '\n\nThe user can send new documents.'
            : '\n\nThe user cannot send new documents.');

    return DialogCallout(
      tone: DialogTone.danger,
      title: 'Rejected$when${code == null ? '' : ': ${code.label}'}',
      message: ((reason == null || reason.isEmpty)
              ? 'No notes were written.'
              : reason) +
          resubmit,
    );
  }
}

/// One document: thumbnail (tap to enlarge) for images, an Open button for
/// PDFs and anything that fails to render as an image.
class _CredentialTile extends ConsumerWidget {
  final CredentialDoc doc;

  const _CredentialTile({required this.doc});

  void _open(String url) => web.window.open(url, '_blank');

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final url = ref.watch(credentialUrlProvider(doc.source));

    return SizedBox(
      width: 230,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            height: 160,
            width: 230,
            decoration: BoxDecoration(
              color: AppColors.dashBg,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: AppColors.border),
            ),
            clipBehavior: Clip.antiAlias,
            child: url.when(
              loading: () => const Center(
                child: SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              ),
              error: (e, _) => const _TileMessage(
                icon: Icons.lock_outline,
                text: 'This file could not be opened.\nPlease ask your technical team to check file access.',
              ),
              data: (resolved) {
                if (!doc.isImage) {
                  return _TileMessage(
                    icon: Icons.picture_as_pdf_outlined,
                    text: 'PDF document',
                    actionLabel: 'Open',
                    onAction: () => _open(resolved),
                  );
                }

                return InkWell(
                  onTap: () => showAppDialog<void>(
                    context: context,
                    builder: (_) => _Lightbox(url: resolved, title: doc.label),
                  ),
                  child: Image.network(
                    resolved,
                    fit: BoxFit.cover,
                    errorBuilder: (context, error, stack) {
                      debugPrint('Credential failed to load $resolved - $error');
                      return _TileMessage(
                        icon: Icons.insert_drive_file_outlined,
                        text: 'Cannot preview',
                        actionLabel: 'Open',
                        onAction: () => _open(resolved),
                      );
                    },
                  ),
                );
              },
            ),
          ),
          const SizedBox(height: 6),
          Text(
            doc.label,
            softWrap: true,
            style: const TextStyle(fontSize: 13, color: AppColors.text2),
          ),
        ],
      ),
    );
  }
}

class _TileMessage extends StatelessWidget {
  final IconData icon;
  final String text;
  final String? actionLabel;
  final VoidCallback? onAction;

  const _TileMessage({
    required this.icon,
    required this.text,
    this.actionLabel,
    this.onAction,
  });

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: AppColors.text3, size: 30),
          const SizedBox(height: 6),
          Text(
            text,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 11, color: AppColors.text3),
          ),
          if (actionLabel != null)
            TextButton(onPressed: onAction, child: Text(actionLabel!)),
        ],
      ),
    );
  }
}

class _Lightbox extends StatelessWidget {
  final String url;
  final String title;

  const _Lightbox({required this.url, required this.title});

  @override
  Widget build(BuildContext context) {
    // The title bar moves the window; the picture itself pans and zooms.
    return AppDialogShell(
      title: title,
      icon: Icons.image_outlined,
      size: AppDialogSize.wide,
      scrollBody: false,
      bodyPadding: EdgeInsets.zero,
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.62,
        child: ColoredBox(
          color: Colors.black,
          child: InteractiveViewer(
            child: Center(child: Image.network(url, fit: BoxFit.contain)),
          ),
        ),
      ),
    );
  }
}