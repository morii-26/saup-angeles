import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '/enum/responder_availability.dart';
import '/models/responder_model.dart';
import '/providers/responder_provider.dart';
import '/providers/team_provider.dart';
import '/widgets/common/app_dialog.dart';
import '/widgets/common/dialog_kit.dart';
import 'dispatched_reports_history.dart';

Future<void> showResponderDetailsDialog(
  BuildContext context, {
  required ResponderModel responder,
}) {
  return showAppDialog<void>(
    context: context,
    builder: (_) => ResponderDetailsDialog(responder: responder),
  );
}

/// A responder's profile, opened by clicking a row in the Responder table.
///
/// "View Dispatched Reports" reveals the history log (with its date filter)
/// under the profile instead of opening a second dialog.
class ResponderDetailsDialog extends ConsumerStatefulWidget {
  /// The row that was clicked. Availability is then kept live from Firestore
  /// (see [responderByIdProvider]), so the dialog never shows a stale lock.
  final ResponderModel responder;

  const ResponderDetailsDialog({super.key, required this.responder});

  @override
  ConsumerState<ResponderDetailsDialog> createState() =>
      _ResponderDetailsDialogState();
}

class _ResponderDetailsDialogState
    extends ConsumerState<ResponderDetailsDialog> {
  bool _showHistory = false;

  static final _memberSince = DateFormat('MMM d, y');

  @override
  Widget build(BuildContext context) {
    // Live copy; the clicked row until the first snapshot arrives (or if the
    // profile can't be read).
    final responder =
        ref.watch(responderByIdProvider(widget.responder.id)).value ??
            widget.responder;

    final availability = _availability(responder);

    return AppDialogShell(
      title: responder.isPartner ? responder.partnerLabel : responder.fullName,
      subtitle: responder.isPartner
          ? 'Partner officer profile'
          : 'Responder profile',
      icon: Icons.badge_outlined,
      size: AppDialogSize.wide,
      badges: [
        DialogStatusBadge(
          label: responder.isActive ? 'Active' : 'Inactive',
          tone: responder.isActive ? DialogTone.success : DialogTone.danger,
          icon: responder.isActive ? Icons.check_circle : Icons.cancel,
        ),
        DialogStatusBadge(
          label: availability.label,
          tone: availability.tone,
        ),
        if (responder.isTeamLeader && !responder.isPartner)
          const DialogStatusBadge(
            label: 'Team Leader',
            tone: DialogTone.warning,
            icon: Icons.military_tech,
          ),
      ],
      actions: [
        DialogButton.quiet(
          label: 'Close',
          onPressed: () => Navigator.of(context).pop(),
        ),
        DialogButton.secondary(
          label: _showHistory ? 'Hide Dispatched Reports' : 'View Dispatched Reports',
          icon: _showHistory ? Icons.expand_less : Icons.history,
          onPressed: () => setState(() => _showHistory = !_showHistory),
        ),
      ],
      child: DialogSections(
        children: [
          DialogSection(
            title: 'Profile',
            icon: Icons.person_outline,
            child: DialogFieldGrid(
              minColumnWidth: 220,
              children: [
                DialogField(
                  label: responder.isPartner ? 'Badge Number' : 'Responder Code',
                  value: responder.codeOrBadge,
                  emphasize: true,
                ),
                DialogField(label: 'Full Name', value: responder.fullName),
                DialogField(label: 'Role', value: responder.role.displayName),
                if (responder.isNonLoginable)
                  DialogField(
                    label: 'Sign-in',
                    value: 'None (non-loginable account)',
                  ),
                if (!responder.isPartner)
                  DialogField(
                    label: 'Team Leader',
                    value: responder.isTeamLeader ? 'Yes' : 'No',
                  ),
                if (!responder.isPartner)
                  DialogField(
                    label: 'Team',
                    value: ref
                            .watch(teamsByIdProvider)[responder.teamID]
                            ?.teamName ??
                        'No team',
                  ),
                DialogField(
                  label: 'Agency / Station',
                  value: responder.assignedAgencyName,
                ),
                DialogField(label: 'Email', value: responder.email),
                DialogField(
                  label: 'Contact Number',
                  value: responder.contactNumber,
                ),
                if (responder.isPartner) ...[
                  DialogField(label: 'Rank', value: responder.rank),
                  DialogField(label: 'Unit', value: responder.unit),
                ],
                DialogField(
                  label: 'Account Status',
                  value: responder.isActive ? 'Active' : 'Inactive',
                ),
                DialogField(
                  label: 'Availability',
                  value: '${availability.label} (${availability.description})',
                ),
                if (responder.isOnIncident)
                  DialogField(
                    label: 'Current Report',
                    value: responder.currentReportID,
                  ),
                DialogField(
                  label: 'Account Created',
                  value: _memberSince.format(responder.createdAt.toLocal()),
                ),
              ],
            ),
          ),
          if (_showHistory)
            DialogSection(
              title: 'Dispatched Reports',
              icon: Icons.history,
              description: 'Every incident this responder has been sent to, '
                  'newest first. Filter by the date they were dispatched.',
              child: DispatchedReportsHistory(responder: responder),
            ),
        ],
      ),
    );
  }

  /// The same three states the table's Availability column shows.
  ({String label, String description, DialogTone tone}) _availability(
    ResponderModel r,
  ) {
    final a = r.availability;

    return (
      label: a.label,
      description: a.description,
      tone: switch (a) {
        ResponderAvailability.onDuty => DialogTone.success,
        ResponderAvailability.onIncident => DialogTone.info,
        ResponderAvailability.offDuty => DialogTone.warning,
      },
    );
  }
}
