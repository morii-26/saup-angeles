
import 'package:cloud_functions/cloud_functions.dart'
    show FirebaseFunctionsException;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '/enum/emergency_type.dart';
import '/utils/admin/department_style.dart';
import '/enum/fire_type.dart';
import '/enum/report_status.dart';
import '/enum/report_type.dart';
import '/enum/police_concern_type.dart';
import '/enum/report_priority.dart';
import '/models/prank_flag_result.dart';
import '/models/report_model.dart';
import '/models/reporter_account.dart';
import '/models/reporter_snapshot.dart';
import '/models/service_status_summary.dart';
import '/repositories/responder_assignment_repository.dart'
    show ResponderUnavailableException;
import '/utils/app_colors.dart';
import '/utils/duplicate_report_finder.dart';
import '/utils/map_circles.dart';
import '/utils/report_priority_style.dart';
import '/utils/title_case.dart';
import '/viewmodels/reports_viewmodel.dart';
import 'dispatch_note_composer.dart';
import 'prank_dispute_dialog.dart';
import 'export_report_pdf_button.dart';
import 'report_media_section.dart';
import 'forward_report_dialog.dart';
import 'report_type_badge.dart';
import 'reporter_avatar.dart';
import 'response_progress_tracker.dart';
import 'reporter_verification_badge.dart';
import 'responder_selector_dialog.dart';
import 'responder_tracking_dialog.dart';
import '/widgets/common/app_dialog.dart';
import '/widgets/common/dialog_kit.dart';
import '/widgets/common/updated_ago_text.dart';
import '/widgets/reports/responder_collaboration_sections.dart';
import '/providers/admin/emergency_service_provider.dart';
import '/providers/auth_provider.dart';
import '/providers/report_address_provider.dart';
import '/providers/reporter_verification_provider.dart';

/// Shared label for the Report Type column and the detail dialog.
String reportTypeLabel(ReportType type) => type.label;

/// Shared label for the (police-only) Concern Type column and detail dialog.
String policeConcernTypeLabel(PoliceConcernTypeEnum type) {
  switch (type) {
    case PoliceConcernTypeEnum.noiseComplaint:
      return 'Noise Complaint';
    case PoliceConcernTypeEnum.lostItem:
      return 'Lost Item';
    case PoliceConcernTypeEnum.minorDispute:
      return 'Minor Dispute';
    case PoliceConcernTypeEnum.suspiciousActivity:
      return 'Suspicious Activity';
    case PoliceConcernTypeEnum.vandalism:
      return 'Vandalism';
    case PoliceConcernTypeEnum.requestForReport:
      return 'Request for Report';
    case PoliceConcernTypeEnum.other:
      return 'Other';
  }
}

/// [allowDispatch] controls whether the Dispatch action appears at all.
/// Pass `false` from a view-only context (the Reports tab), so opening a
/// report there is purely informational and can't change who's assigned
/// to it. (Releasing a responder is no longer done from the dashboard —
/// responders clear their own incidents from the mobile app.)
///
/// [allowDispatch] also gates "Close without dispatch" (dismiss this
/// station's response when the service isn't needed). [allowReopen] adds
/// "Reopen" for a resolved response; the Reports tab opts in, since resolved
/// reports aren't listed under Live Incidents.
///
/// [allowPriorityEdit] controls whether the "Set Priority" dropdown is
/// shown. Defaults to true for Live Incidents; the Reports tab passes
/// `false` explicitly (it's view-only — see reports_view.dart), same as it
/// already does for [allowDispatch].
///
/// [allowFireTypeEdit] turns the "Type of Fire" field of a fire report into a
/// dropdown so a fire dispatcher can correct a misreported type. Off by
/// default; Live Incidents opts in. The dropdown also needs the signed-in
/// dispatcher to belong to the fire department and the report to be unresolved,
/// so a police / medical dispatcher who only sees a forwarded fire report, the
/// Super Admin and the resolved-history views always get the read-only value.
///
/// [allowTrackResponder] adds a "Track Responder" button to the footer while
/// the report has an assigned responder and is dispatched or on scene (see
/// ReportModel.isResponderTrackable). Off by default: only the dispatcher
/// views that can read `responderLocations` opt in.
///
/// [allowPrankFlag] adds the "Flag as Prank Report" / "Remove Prank Flag"
/// toggle under the header. Off by default; the dispatcher's Live Incidents
/// and Reports views opt in. (A report that IS flagged shows a read-only
/// PRANK banner everywhere, regardless of this flag.)
Future<void> showReportDetailDialog(
  BuildContext context,
  String reportID, {
  bool allowDispatch = true,
  bool allowPriorityEdit = true,
  bool allowFireTypeEdit = false,
  bool allowExportPdf = false,
  bool allowTrackResponder = false,
  bool allowPrankFlag = false,
  bool allowReopen = false,
  bool allowDispatcherNotes = true,
  ReportModel? Function(WidgetRef ref)? reportSource,
  Map<String, String> Function(WidgetRef ref)? reporterNames,
  VoidCallback? onShowOnMap,
}) {
  // A standard modal dialog like every other one in the app: dark barrier,
  // the dashboard behind is blocked until it is closed, and it is movable by
  // its header (see showAppDialog).
  return showAppDialog<void>(
    context: context,
    builder: (_) => ReportDetailDialog(
      reportID: reportID,
      allowDispatch: allowDispatch,
      allowPriorityEdit: allowPriorityEdit,
      allowFireTypeEdit: allowFireTypeEdit,
      allowExportPdf: allowExportPdf,
      allowTrackResponder: allowTrackResponder,
      allowPrankFlag: allowPrankFlag,
      allowReopen: allowReopen,
      allowDispatcherNotes: allowDispatcherNotes,
      reportSource: reportSource,
      reporterNames: reporterNames,
      onShowOnMap: onShowOnMap,
    ),
  );
}

/// Takes a reportID (not a ReportModel snapshot) and watches the live state,
/// so the status chip updates the moment the accept write lands.
class ReportDetailDialog extends ConsumerWidget {
  final String reportID;

  /// When false, the Dispatch action is hidden — the dialog is view-only
  /// (used by the Reports tab).
  final bool allowDispatch;

  /// When false, the "Set Priority" dropdown is replaced by a plain,
  /// read-only priority chip.
  final bool allowPriorityEdit;

  /// When true, a fire dispatcher can change the "Type of Fire" of an open fire
  /// report from a dropdown (see [showReportDetailDialog]).
  final bool allowFireTypeEdit;

  /// When true, an "Export PDF" button is shown in the footer (used by the
  /// Reports tab).
  final bool allowExportPdf;

  /// When true, a "Track Responder" button is shown in the footer while the
  /// report is trackable (responder assigned, dispatched or on scene).
  final bool allowTrackResponder;

  /// When true, the prank flag toggle is shown under the header (any report
  /// status). When false, a flagged report still shows a read-only banner.
  final bool allowPrankFlag;

  /// When true, a "Reopen" button is shown for a resolved response.
  final bool allowReopen;

  /// When true (the default), the dispatcher can add notes under "Dispatcher
  /// Notes" for as long as their station's response is open, independent of
  /// [allowDispatch]: notes are not a dispatch action, so the Reports tab and
  /// the dashboard home list offer them too. Needs this station's own response,
  /// so the Super Admin (who has none) never sees the box.
  final bool allowDispatcherNotes;

  /// Where to watch the live report. Defaults to the signed-in dispatcher's
  /// department stream; the Super Admin passes its all-departments source,
  /// e.g. `(ref) => ref.watch(globalReportByIdProvider(id))`. Called from
  /// build, so the `ref.watch` inside it keeps the dialog live.
  final ReportModel? Function(WidgetRef ref)? reportSource;

  /// Reporter full names keyed by userID. Defaults to the dispatcher's
  /// ReportViewModel lookup; the Super Admin passes the `users` stream names.
  final Map<String, String> Function(WidgetRef ref)? reporterNames;

  /// When given, a "Show on map" button is added to the footer.
  final VoidCallback? onShowOnMap;

  const ReportDetailDialog({
    super.key,
    required this.reportID,
    this.allowDispatch = true,
    this.allowPriorityEdit = true,
    this.allowFireTypeEdit = false,
    this.allowExportPdf = false,
    this.allowTrackResponder = false,
    this.allowPrankFlag = false,
    this.allowReopen = false,
    this.allowDispatcherNotes = true,
    this.reportSource,
    this.reporterNames,
    this.onShowOnMap,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final source = reportSource;
    final report =
        source != null ? source(ref) : ref.watch(reportByIdProvider(reportID));

    if (report == null) {
      final held = ref.watch(
        reportProvider.select(
          (s) => s.heldReports.any((r) => r.reportID == reportID),
        ),
      );

      if (held) {
        return AppDialogShell(
          title: 'Report On Hold',
          size: AppDialogSize.compact,
          icon: Icons.gpp_maybe_outlined,
          iconColor: AppColors.text2,
          actions: [
            DialogButton(
              label: 'Close',
              onPressed: () => Navigator.of(context).pop(),
            ),
          ],
          child: const Text(
            'This report is flagged as a prank, or is a pending report from a '
            'sender with a prank-flagged report, so it is held out of Live '
            'Incidents and Reports. Open the Pranks tab to review it. It comes '
            'back when the flag is removed or the dispute is approved.',
            softWrap: true,
            style: TextStyle(fontSize: 14.5, height: 1.5),
          ),
        );
      }

      return AppDialogShell(
        title: 'Report Not Available',
        size: AppDialogSize.compact,
        icon: Icons.info_outline,
        iconColor: AppColors.text2,
        actions: [
          DialogButton(
            label: 'Close',
            onPressed: () => Navigator.of(context).pop(),
          ),
        ],
        child: const Text(
          'This report is no longer available. It may have been removed.',
          softWrap: true,
          style: TextStyle(fontSize: 14.5, height: 1.5),
        ),
      );
    }

    final namesSource = reporterNames;
    final storedName = namesSource != null
        ? namesSource(ref)[report.userID]
        : ref
            .watch(reportProvider.select((s) => s.reporters[report.userID]))
            ?.fullName;
    // Locked verified-profile snapshot first, then the live account name.
    final lockedName = report.lockedReporterName;
    final reporterName = lockedName != null
        ? lockedName
        : (storedName?.trim().isNotEmpty ?? false)
        ? storedName!
        : report.reporterName.trim().isNotEmpty
            ? report.reporterName
            : report.contactNumber.isNotEmpty
                ? 'Guest (${report.contactNumber})'
                : 'Unknown reporter';

    // Fire type correction: only a fire-department dispatcher, only on an open
    // fire report, only where the opening view opted in.
    final canEditFireType = allowFireTypeEdit &&
        report.emergencyType == EmergencyType.fire &&
        report.status != ReportStatus.resolved &&
        ref.watch(currentDispatcherProvider)?.department == EmergencyType.fire;

    // Dispatch while no responder is assigned; reassign while the response is
    // still `accepted` (before the responder app has sent them en route).
    final canDispatch = allowDispatch &&
        (report.status == ReportStatus.pending ||
            report.status == ReportStatus.accepted);
    final isReassign = report.assignedTo.isNotEmpty;

    // This station's own response (null for a raw report, e.g. Super Admin).
    final response = report.response;
    final canCloseWithoutDispatch = allowDispatch &&
        response != null &&
        (response.status == ReportStatus.pending ||
            response.status == ReportStatus.accepted);
    final canReopen =
        allowReopen && response != null && response.status == ReportStatus.resolved;

    // Hold: park a case whose responder is needed on a higher-priority
    // report. Resume: take it back once the responder is free again.
    final canHold = allowDispatch &&
        response != null &&
        (response.status == ReportStatus.accepted ||
            response.status == ReportStatus.dispatched);
    final canResume = allowDispatch && response != null && response.isHeld;

    // [cancel] The reporter asked to cancel after this station accepted: the
    // station confirms or declines (mobile cancelReport, 2-minute window).
    final canDecideCancel =
        allowDispatch && response != null && response.hasCancelRequest;

    final canTrack = allowTrackResponder && report.isResponderTrackable;

    // Forward Report: any station whose own response is still open. The
    // primary service's station can add other departments; every station can
    // ask another station of its OWN department for help. Offered even when
    // no secondary service exists yet, since that is exactly when one is
    // usually missing. (The Cloud Function enforces the same rules.)
    final canForward = allowDispatch && response != null && response.isOpen;

    // PDF export is offered for RESOLVED reports only. The dialog watches the
    // live report, so the button also disappears if the report is reopened.
    final showExportPdf = allowExportPdf && report.canExportPdf;

    // Station names for the "Service Response Statuses" section.
    final stations = ref.watch(emergencyServicesProvider).value;
    final stationNames = {
      if (stations != null) for (final station in stations) station.id: station.name,
    };

    // This station's live response: its notes and uploads. Every change the
    // responder makes (a note, a file, a status step) arrives through
    // reportByIdProvider, so this dialog re-renders by itself.
    final ownResponse = report.response;

    final hasLocation = report.location.latitude != 0 ||
        report.location.longitude != 0;

    // Street address for the coordinates (best effort, cached by the provider).
    // Prefer the address the reporter confirmed on the mobile form; only
    // reverse-geocode the pin when the report has none (older / SMS reports).
    final addressAsync = (hasLocation && report.address.isEmpty)
        ? ref.watch(reportAddressProvider((
            latitude: report.location.latitude,
            longitude: report.location.longitude,
          )))
        : null;
    final addressText = report.address.isNotEmpty
        ? report.address
        : addressAsync == null
        ? 'No location was recorded'
        : addressAsync.when(
            loading: () => 'Looking up the address…',
            error: (_, _) => 'Address not available',
            data: (value) =>
                value ?? 'Address not available. Use the landmark or coordinates.',
          );
    final landmark = _landmarkText(report);

    // The reporter's own address from their profile (a different thing from
    // the incident address above). A guest / SMS reporter has no account.
    // With a snapshot the profile address is the locked one and the live
    // account is not consulted at all, so later profile edits cannot change it.
    final snapshot = report.reporterSnapshot;
    final ({String text, bool provided}) reporterAddress = snapshot != null
        ? (snapshot.address.isEmpty
            ? (text: _notProvided, provided: false)
            : (text: snapshot.address, provided: true))
        : !report.hasAppUser
        ? (text: _notProvided, provided: false)
        : ref.watch(reporterAccountProvider(report.userID)).when(
              loading: () =>
                  (text: 'Looking up the reporter\'s profile…', provided: false),
              error: (_, _) => (text: 'Could not be loaded', provided: false),
              data: (account) {
                final value = account?.address.trim() ?? '';

                return value.isEmpty
                    ? (text: _notProvided, provided: false)
                    : (text: value, provided: true);
              },
            );

    // ── Actions (right column). Same rules as before, just moved out of the
    // footer so they sit next to the unit and status they act on.
    final actionButtons = <Widget>[
      if (canDispatch)
        DialogButton(
          label: isReassign ? 'Change Assigned Responder' : 'Assign a Responder',
          icon: Icons.send_outlined,
          onPressed: () {
            showAppDialog<void>(
              context: context,
              builder: (_) => ResponderSelectorDialog(report: report),
            );
          },
        ),
      if (canForward)
        DialogButton.secondary(
          label: 'Forward to Another Department',
          icon: Icons.forward_to_inbox_outlined,
          onPressed: () => showForwardReportDialog(context, report),
        ),
      if (canTrack)
        DialogButton.secondary(
          label: 'Track Responder Location',
          icon: Icons.person_pin_circle_outlined,
          onPressed: () => showResponderTrackingDialog(context, report.reportID),
        ),
      if (onShowOnMap != null)
        DialogButton.secondary(
          label: 'Show on Map',
          icon: Icons.map_outlined,
          onPressed: () {
            Navigator.of(context).pop();
            onShowOnMap!();
          },
        ),
      if (showExportPdf)
        ExportReportPdfButton(report: report, reporterName: reporterName),
      if (canCloseWithoutDispatch)
        DialogButton.secondary(
          label: 'Close – No Responder Needed',
          icon: Icons.do_not_disturb_on_outlined,
          onPressed: () => _runResponseAction(
            context,
            ref,
            title: 'Close this report without sending anyone?',
            message: 'Your station will mark its part of this report as '
                'finished without sending a responder'
                '${report.assignedTo.isEmpty ? '' : ' and the assigned responder will be freed up'}. '
                'Use this when your service is not needed. The whole '
                'report is only resolved once every service involved has '
                'finished.',
            confirmLabel: 'Yes, Close It',
            successMessage: 'Your part of this report has been closed.',
            action: (vm) => vm.closeResponseWithoutDispatch(report.reportID),
          ),
        ),
      if (canHold)
        DialogButton.secondary(
          label: 'Put on Hold',
          icon: Icons.pause_circle_outline,
          onPressed: () => _runResponseAction(
            context,
            ref,
            title: 'Put this report on hold?',
            message: 'Use this when the responder is needed on a '
                'higher-priority report. The report is marked "On Hold" '
                '(the responder sees it as parked on their app) and the '
                'responder${report.hasPartner ? ' and their partner are' : ' is'} '
                'freed up. Resume it when they are free.',
            confirmLabel: 'Yes, Put on Hold',
            successMessage: 'The report is on hold.',
            action: (vm) => vm.holdResponse(report.reportID),
          ),
        ),
      if (canDecideCancel) ...[
        DialogButton(
          label: 'Confirm Cancellation',
          icon: Icons.cancel_outlined,
          onPressed: () => _runResponseAction(
            context,
            ref,
            title: 'Confirm the reporter\'s cancellation?',
            message: 'The reporter asked to cancel this report. Your '
                'station\'s part is marked \"Cancelled\" and the assigned '
                'responder is freed.',
            confirmLabel: 'Yes, Cancel It',
            successMessage: 'The report was cancelled.',
            action: (vm) => vm.confirmCancelRequest(report.reportID),
          ),
        ),
        DialogButton.secondary(
          label: 'Keep Responding',
          icon: Icons.undo,
          onPressed: () => _runResponseAction(
            context,
            ref,
            title: 'Decline the cancellation?',
            message: 'The report stays active and your responder carries '
                'on. The reporter is not able to cancel it again.',
            confirmLabel: 'Yes, Keep Responding',
            successMessage: 'The cancellation was declined.',
            action: (vm) => vm.declineCancelRequest(report.reportID),
          ),
        ),
      ],
      if (canResume)
        DialogButton(
          label: 'Resume This Report',
          icon: Icons.play_circle_outline,
          onPressed: () => _runResponseAction(
            context,
            ref,
            title: 'Resume this report?',
            message: 'The report goes back to where it was before the hold '
                'and the assigned responder is locked to it again. A '
                'partner officer has to be paired again.',
            confirmLabel: 'Yes, Resume',
            successMessage: 'The report has been resumed.',
            action: (vm) => vm.resumeResponse(report.reportID),
          ),
        ),
      if (canReopen)
        DialogButton.secondary(
          label: 'Reopen This Report',
          icon: Icons.replay,
          onPressed: () => _runResponseAction(
            context,
            ref,
            title: 'Reopen this report?',
            message: 'Your station\'s part of this report goes back to '
                '"Pending". The assigned responder and the arrival time '
                'are cleared so you can send someone again.',
            confirmLabel: 'Yes, Reopen',
            successMessage: 'The report has been reopened.',
            action: (vm) => vm.reopenResponse(report.reportID),
          ),
        ),
      if (allowPrankFlag)
        _PrankFlagBar(report: report, editable: true, inline: true),
    ];

    // ── Left column: the incident itself (where, what, who reported).
    final leftColumn = <Widget>[
      _Card(
        accent: landmark.isNotEmpty,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const _CardTitle(icon: Icons.place_outlined, title: 'Where It Happened'),
            _LandmarkCallout(text: landmark),
            const SizedBox(height: 12),
            DialogFieldGrid(
              minColumnWidth: 170,
              spacing: 16,
              runSpacing: 12,
              children: [
                DialogField(
                  label: 'Report Address (Incident Location)',
                  value: addressText,
                  emphasize: true,
                  wide: true,
                ),
                if (hasLocation)
                  DialogField(
                    label: 'Coordinates (Latitude, Longitude)',
                    value:
                        '${report.location.latitude}, ${report.location.longitude}',
                    selectable: true,
                    wide: true,
                  ),
                if (hasLocation && report.locationAccuracy != null)
                  DialogField(
                    label: 'GPS Accuracy',
                    value: '${formatAccuracy(report.locationAccuracy!)} '
                        '(the pin is within this distance of the real position)',
                    wide: true,
                  ),
              ],
            ),
          ],
        ),
      ),
      // Reporter details sit second, right under the location, with the
      // account's verification status next to the name.
      _Card(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const _CardTitle(icon: Icons.person_outline, title: 'Who Reported It'),
            // Who it is at a glance: picture, name, and whether the account is
            // verified.
            _ReporterHeader(
              userID: report.userID,
              name: reporterName,
              snapshot: report.reporterSnapshot,
            ),
            const SizedBox(height: 16),
            DialogFieldGrid(
              minColumnWidth: 150,
              spacing: 16,
              runSpacing: 12,
              children: [
                if (report.reporterContactNumber.trim().isNotEmpty)
                  DialogField(
                    label: 'Contact Number',
                    value: report.reporterContactNumber,
                  ),
                DialogField(
                  label: 'Reporter Address (Registered Location)',
                  wide: true,
                  valueWidget: _ReporterAddressValue(
                    text: reporterAddress.text,
                    provided: reporterAddress.provided,
                  ),
                ),
              ],
            ),
            if (snapshot != null) ...[
              const SizedBox(height: 12),
              _SnapshotNote(snapshot: snapshot),
            ] else if (report.hasAppUser) ...[
              const SizedBox(height: 12),
              const _LiveProfileNote(),
            ],
          ],
        ),
      ),
      if (report.isCorroborated || report.hasFollowUps)
        _Card(
          accent: report.isCorroborated,
          child: _ReportersCard(report: report),
        ),
      _Card(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const _CardTitle(icon: Icons.emergency_outlined, title: 'What Happened'),
            DialogFieldGrid(
              minColumnWidth: 150,
              spacing: 16,
              runSpacing: 12,
              children: [
                DialogField(
                  label: 'Type of Emergency',
                  value: report.emergencyType.label,
                  emphasize: true,
                ),
                DialogField(
                  label: 'How It Was Reported',
                  value: reportTypeLabel(report.reportType),
                ),
                if (report.emergencyType == EmergencyType.police &&
                    report.policeConcernType != null)
                  DialogField(
                    label: 'Type of Police Concern',
                    value: policeConcernTypeLabel(report.policeConcernType!),
                    wide: true,
                  ),
                if (report.emergencyType == EmergencyType.fire &&
                    (report.fireType != null || canEditFireType))
                  DialogField(
                    label: 'Type of Fire',
                    value: report.fireType?.label,
                    valueWidget: canEditFireType
                        ? _FireTypeEditor(report: report)
                        : null,
                    wide: true,
                  ),
                if (report.assignedAgencyLabel.isNotEmpty)
                  DialogField(
                    label: 'Assigned Agency',
                    value: report.assignedAgencyLabel,
                  ),
                DialogField(
                  label: 'Reported On',
                  value: _formatDate(report.createdAt),
                ),
                // SMS reports only: when the reporter's phone wrote the text
                // (the report above is dated when it was logged).
                if (report.reportedAt != null)
                  DialogField(
                    label: 'SMS Sent On',
                    value: _formatDate(report.reportedAt!),
                  ),
                if (report.resolvedAt != null)
                  DialogField(
                    label: 'Resolved On',
                    value: _formatDate(report.resolvedAt!),
                  ),
              ],
            ),
          ],
        ),
      ),
      if (report.guidanceAnswers.isNotEmpty)
        _Card(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const _CardTitle(
                icon: Icons.fact_check_outlined,
                title: 'Answers to Safety Questions',
              ),
              for (final answer in report.guidanceAnswers)
                _GuidanceRow(question: answer.question, answer: answer.answer),
            ],
          ),
        ),
      // SMS reports carry no free-text description (their context is the
      // landmark and the guidance answers).
      if (report.description.trim().isNotEmpty ||
          report.reportType != ReportType.sms)
        _Card(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const _CardTitle(
                icon: Icons.notes_outlined,
                title: 'Reporter\'s Description',
              ),
              DialogTextBlock(
                report.description,
                emptyText: 'The reporter did not write a description.',
              ),
            ],
          ),
        ),
      // Optional, police reports: what the reporter said about the suspect.
      if (report.suspectDescription.trim().isNotEmpty)
        _Card(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const _CardTitle(
                icon: Icons.person_search_outlined,
                title: 'Suspect Information',
              ),
              DialogTextBlock(report.suspectDescription),
            ],
          ),
        ),
      if (report.additionalInformation.trim().isNotEmpty)
        _Card(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const _CardTitle(
                icon: Icons.sticky_note_2_outlined,
                title: 'Extra Notes From the Reporter',
              ),
              DialogTextBlock(report.additionalInformation),
            ],
          ),
        ),
      if (report.victims.isNotEmpty)
        _Card(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _CardTitle(
                icon: Icons.personal_injury_outlined,
                title: 'People Affected (${report.victims.length})',
              ),
              for (final victim in report.victims)
                _MapBlock(
                  entries: victim is Map
                      ? Map<String, dynamic>.from(victim)
                      : {'victim': victim},
                ),
            ],
          ),
        ),
      _Card(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _CardTitle(
              icon: Icons.attach_file,
              title: 'Photos and Videos (${report.attachments.length})',
            ),
            ReportMediaSection(attachments: report.attachments),
          ],
        ),
      ),
      Padding(
        padding: const EdgeInsets.only(left: 4),
        child: SelectableText(
          'Report ID (for technical support): ${report.reportID}',
          style: const TextStyle(fontSize: 11, color: AppColors.text3),
        ),
      ),
    ];

    // ── Right column: who is handling it and what to do next.
    final rightColumn = <Widget>[
      if (actionButtons.isNotEmpty)
        _Card(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const _CardTitle(icon: Icons.bolt_outlined, title: 'Actions'),
              for (var i = 0; i < actionButtons.length; i++) ...[
                if (i > 0) const SizedBox(height: 8),
                SizedBox(width: double.infinity, child: actionButtons[i]),
              ],
            ],
          ),
        ),
      _Card(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const _CardTitle(
              icon: Icons.local_shipping_outlined,
              title: 'Who Is Responding',
            ),
            DialogFieldGrid(
              minColumnWidth: 150,
              spacing: 16,
              runSpacing: 12,
              children: [
                DialogField(
                  label: 'Assigned Agency',
                  value: report.assignedAgencyLabel,
                  wide: true,
                ),
                // "PO1 Juan Dela Cruz & PO2 Pedro Santos" when a buddy-system
                // partner is paired, else just the responder.
                DialogField(
                  label: report.hasPartner ? 'Assigned Unit' : 'Assigned Responder',
                  value: report.assignedTo.isNotEmpty
                      ? report.assignedUnitLabel
                      : 'No one assigned yet',
                  emphasize: report.assignedTo.isNotEmpty,
                  wide: true,
                ),
                if (report.dispatchedAt != null)
                  DialogField(
                    label: 'Responder Sent At',
                    value: _formatDate(report.dispatchedAt!),
                    wide: true,
                  ),
              ],
            ),
          ],
        ),
      ),
      // What the dispatcher told the responder (saved on the response by the
      // "Assign a Responder" dialog).
      if (ownResponse != null)
        _Card(
          child: DispatchInstructionsSection(
            response: ownResponse,
            // Open for as long as the response is: pending, accepted,
            // dispatched or on scene. Closed once it is resolved.
            composer: allowDispatcherNotes && ownResponse.isOpen
                ? DispatchNoteComposer(reportId: report.reportID)
                : null,
          ),
        ),
      _Card(
        child: ServiceStatusesSection(
          entries: report.serviceStatusEntries,
          stationNames: stationNames,
        ),
      ),
      if (ownResponse != null)
        _Card(child: ResponderNotesSection(response: ownResponse)),
      if (ownResponse != null)
        _Card(child: ResponderAttachmentsSection(response: ownResponse)),
      // Super Admin: no station of their own, so show every service's full
      // response (dispatch instructions, responder notes, times) instead.
      if (ownResponse == null && report.allResponses.isNotEmpty)
        _Card(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const _CardTitle(
                icon: Icons.local_shipping_outlined,
                title: 'Services Responding',
              ),
              for (final response in report.allResponses)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: ServiceResponseDetailCard(
                    response: response,
                    stationNames: stationNames,
                  ),
                ),
            ],
          ),
        ),
    ];

    return AppDialogShell(
      title: 'Incident Report',
      referenceNumber: report.referenceNumber,
      size: AppDialogSize.report,
      // 85% of the window wide (max 1200px) and 85% tall, whatever the report
      // holds, so the dialog doesn't jump in size between reports. Both are
      // read from the window size every build, so resizing the browser
      // resizes the dialog.
      heightFraction: 0.85,
      scrollBody: false, // each column scrolls on its own, see _TwoPane
      bodyPadding: EdgeInsets.zero,
      // No unlabelled pills next to the title: every status, type and priority
      // is shown below with its own label.
      headerExtra: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 18,
              runSpacing: 8,
              children: [
                _Labeled(
                  label: 'Report Status:',
                  child: DialogStatusBadge(
                    label: _humanize(report.headlineStatus.name),
                    tone: _statusTone(report.headlineStatus),
                  ),
                ),
                _Labeled(
                  label: 'Report Type:',
                  child: ReportTypeBadge(type: report.reportType),
                ),
              ],
            ),
          ),
          _ServicesRow(report: report),
          _PrioritySelector(report: report, editable: allowPriorityEdit),
          // YOUR department's response gets the step-by-step progress bar
          // (live: it follows the response document). Other services, and the
          // Super Admin's cross-service view, keep the compact status badges
          // in the row above and in "Service Response Statuses".
          if (ownResponse != null) ...[
            const SizedBox(height: 4),
            ResponseProgressTracker(
              response: ownResponse,
              reportedAt: report.createdAt,
            ),
          ],
        ],
      ),
      // A flagged report keeps its red strip; the toggle itself is in Actions.
      banner:
          report.isPrank ? _PrankFlagBar(report: report, editable: false) : null,
      actions: [
        DialogButton.quiet(
          label: 'Close',
          onPressed: () => Navigator.of(context).pop(),
        ),
      ],
      child: _TwoPane(left: leftColumn, right: rightColumn),
    );
  }
}

/// Landmark text from the reporting app (`locationDescription`) and/or the
/// one typed in Log SMS Report (`landmark`), without repeating itself.
String _landmarkText(ReportModel report) {
  final parts = <String>[];

  for (final raw in [report.locationDescription, report.landmark]) {
    final value = raw.trim();

    if (value.isNotEmpty && !parts.contains(value)) parts.add(value);
  }

  return parts.join('\n');
}

/// Status pill colours: waiting = amber, active response = blue,
/// finished = green.
DialogTone _statusTone(ReportStatus status) {
  switch (status) {
    case ReportStatus.pending:
      return DialogTone.warning;
    case ReportStatus.resolved:
      return DialogTone.success;
    default:
      return DialogTone.info;
  }
}

// ─── Pieces ────────────────────────────────────────────────────────────────

// ─── Two-column layout ─────────────────────────────────────────────────────

/// Below this body width the two columns stack into one scrolling column.
const double _twoPaneBreakpoint = 840;

/// Left = the incident (where, what, who reported); right = operations
/// (actions, unit, service statuses, notes). Side by side each column scrolls
/// on its own, so the Actions card never scrolls away while a dispatcher reads
/// the guidance answers. On a narrow window everything stacks and the whole
/// body scrolls.
class _TwoPane extends StatelessWidget {
  final List<Widget> left;
  final List<Widget> right;

  const _TwoPane({required this.left, required this.right});

  static const double _gap = 14;

  static List<Widget> _spaced(List<Widget> items) => [
        for (var i = 0; i < items.length; i++) ...[
          if (i > 0) const SizedBox(height: _gap),
          items[i],
        ],
      ];

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: AppColors.dashBg,
      child: LayoutBuilder(
        builder: (context, constraints) {
          if (constraints.maxWidth < _twoPaneBreakpoint) {
            return _PaneScroll(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: _spaced([...right.take(1), ...left, ...right.skip(1)]),
              ),
            );
          }

          return Row(
            // stretch: each pane fills the dialog's height (and its own
            // scrollbar sits at the dialog's edge), instead of ending where
            // its content ends.
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                flex: 11,
                child: _PaneScroll(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: _spaced(left),
                  ),
                ),
              ),
              Expanded(
                flex: 9,
                child: _PaneScroll(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: _spaced(right),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// A scroll view with its own controller, so two panes side by side never
/// share (and fight over) the primary scroll controller.
class _PaneScroll extends StatefulWidget {
  final Widget child;

  const _PaneScroll({required this.child});

  @override
  State<_PaneScroll> createState() => _PaneScrollState();
}

class _PaneScrollState extends State<_PaneScroll> {
  final ScrollController _controller = ScrollController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scrollbar(
      controller: _controller,
      child: SingleChildScrollView(
        controller: _controller,
        padding: const EdgeInsets.all(18),
        child: widget.child,
      ),
    );
  }
}

/// Compact white card with a thin border. [accent] outlines it in the brand
/// colour (used for the location card when a landmark is present).
class _Card extends StatelessWidget {
  final Widget child;
  final bool accent;

  const _Card({required this.child, this.accent = false});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: accent ? AppColors.brand : AppColors.border,
          width: accent ? 1.5 : 1,
        ),
      ),
      child: child,
    );
  }
}

/// Who else reported this incident, and what the same reporter added later.
/// Both are server-written: other people's reports are only counted (never
/// merged), while a repeat from the same reporter is folded in as a follow-up.
class _ReportersCard extends StatelessWidget {
  final ReportModel report;

  const _ReportersCard({required this.report});

  @override
  Widget build(BuildContext context) {
    final others = report.nearbyReportCount;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _CardTitle(
          icon: Icons.groups_outlined,
          title: report.isCorroborated
              ? '${report.peopleReporting} People Reported This'
              : 'Follow-up Reports',
        ),
        if (report.isCorroborated)
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Text(
              '$others other ${others == 1 ? 'person' : 'people'} reported the '
              'same kind of emergency within ${kClusterRadiusMeters.round()} m '
              'in the last hour. Each is counted once; reports from flagged '
              'accounts and prank reports are not counted.',
              softWrap: true,
              style: const TextStyle(
                fontSize: 13,
                height: 1.4,
                color: AppColors.text2,
              ),
            ),
          ),
        if (report.hasFollowUps) ...[
          if (report.isCorroborated) const SizedBox(height: 10),
          Text(
            'More details from the same reporter (${report.followUps.length})',
            style: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: AppColors.text1,
            ),
          ),
          for (final f in report.followUps)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: AppColors.tableHeaderBg,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: AppColors.border),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      [
                        if (f.referenceNumber.isNotEmpty) f.referenceNumber,
                        if (f.createdAt != null) _formatDate(f.createdAt!),
                        if (f.priority != null) '${f.priority} priority',
                      ].join(' · '),
                      softWrap: true,
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: AppColors.text2,
                      ),
                    ),
                    if (f.description.trim().isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: SelectableText(f.description.trim()),
                      ),
                    if (f.additionalInformation.trim().isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: SelectableText(f.additionalInformation.trim()),
                      ),
                    if (f.suspectDescription.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: SelectableText(
                          'Suspect: ${f.suspectDescription}',
                        ),
                      ),
                    if (f.location != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: SelectableText(
                          'Reporter\'s location with this update: '
                          '${f.location!.latitude.toStringAsFixed(6)}, '
                          '${f.location!.longitude.toStringAsFixed(6)}'
                          '${f.locationAccuracy == null ? '' : ' (±${f.locationAccuracy!.round()} m)'}',
                          style: const TextStyle(
                            fontSize: 12,
                            color: AppColors.text2,
                          ),
                        ),
                      ),
                    if (!f.hasDetails)
                      const Padding(
                        padding: EdgeInsets.only(top: 4),
                        child: Text(
                          'No written details.',
                          style: TextStyle(fontSize: 12, color: AppColors.text3),
                        ),
                      ),
                    if (f.victimCount > 0 || f.secondaryServices.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(
                          [
                            if (f.victimCount > 0)
                              '${f.victimCount} '
                                  '${f.victimCount == 1 ? 'person' : 'people'} affected',
                            if (f.secondaryServices.isNotEmpty)
                              'Also needs: ${f.secondaryServices.map((s) => _humanize(s.name)).join(', ')}',
                          ].join(' · '),
                          softWrap: true,
                          style: const TextStyle(
                            fontSize: 12,
                            color: AppColors.text2,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
        ],
      ],
    );
  }
}

class _CardTitle extends StatelessWidget {
  final IconData icon;
  final String title;

  const _CardTitle({required this.icon, required this.title});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        children: [
          Icon(icon, size: 17, color: AppColors.text2),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              title,
              softWrap: true,
              style: const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w700,
                color: AppColors.text1,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The reporter's landmark / location description, large and tinted so a
/// dispatcher sees it before anything else in the location card.
class _LandmarkCallout extends StatelessWidget {
  final String text;

  const _LandmarkCallout({required this.text});

  @override
  Widget build(BuildContext context) {
    final hasText = text.isNotEmpty;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
      decoration: BoxDecoration(
        color: AppColors.brand.withValues(alpha: hasText ? 0.08 : 0.03),
        borderRadius: BorderRadius.circular(6),
        border: Border(
          left: BorderSide(
            color: hasText ? AppColors.brand : AppColors.border,
            width: 4,
          ),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'LANDMARK / LOCATION DESCRIPTION',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.6,
              color: AppColors.text2,
            ),
          ),
          const SizedBox(height: 4),
          SelectableText(
            hasText ? text : 'The reporter did not describe a landmark.',
            style: TextStyle(
              fontSize: hasText ? 16 : 13.5,
              height: 1.35,
              fontWeight: hasText ? FontWeight.w700 : FontWeight.w400,
              color: hasText ? AppColors.text1 : AppColors.text3,
            ),
          ),
        ],
      ),
    );
  }
}

// ─── Prank flag ────────────────────────────────────────────────────────────

/// Prank toggle shown under the header, whatever the report's status. Marked:
/// a red banner with "Remove Prank Flag". Not flagged: an orange "Flag as
/// Prank Report" action that asks for confirmation first (the reporter gets
/// a warning or loses their account). Wording is deliberately plain, for
/// non-technical dispatchers. When [editable] is false (views
/// that don't pass allowPrankFlag) a flagged report still shows the banner,
/// read-only.
///
/// The write goes through ReportViewModel.setPrankFlag -> the
/// setReportPrankFlag Cloud Function, which applies the reporter's strikes.
/// The button flips by itself when the live report stream delivers the new
/// `isPrank`.
class _PrankFlagBar extends ConsumerStatefulWidget {
  final ReportModel report;
  final bool editable;

  /// True inside the Actions card: just the toggle button, no banner chrome.
  final bool inline;

  const _PrankFlagBar({
    required this.report,
    required this.editable,
    this.inline = false,
  });

  @override
  ConsumerState<_PrankFlagBar> createState() => _PrankFlagBarState();
}

class _PrankFlagBarState extends ConsumerState<_PrankFlagBar> {
  bool _busy = false;

  Future<void> _toggle() async {
    // Grab everything that needs `context`/`ref` before the first await.
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    final viewModel = ref.read(reportProvider.notifier);
    final target = !widget.report.isPrank;

    // Marking a prank has consequences for the reporter, so confirm first and
    // ask WHY (kept in the audit log). Removing the mark is a safe undo and
    // needs no confirmation.
    String? reason;

    if (target) {
      reason = await _askPrankReason();
      if (reason == null || !mounted) return;
    }

    setState(() => _busy = true);

    try {
      final result = await viewModel.setPrankFlag(
        widget.report.reportID,
        isPrank: target,
        reason: reason,
      );

      _show(messenger, _successMessage(result), isError: false);

      // A suspension or ban takes this report (and the sender's others) out
      // of the dispatcher tables, so there is nothing left to show here.
      if (result.isPrank && result.reportingRestricted && navigator.mounted) {
        navigator.pop();
      }
    } on FirebaseFunctionsException catch (e) {
      debugPrint('[PRANK] ${e.code}: ${e.message}');
      _show(messenger, _errorMessage(e), isError: true);
    } catch (e, st) {
      debugPrint('[PRANK] unexpected: $e\n$st');
      _show(
        messenger,
        'Could not update the prank flag. Please try again.',
        isError: true,
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Shows what this flag will do to the sender (their strike number) and
  /// requires a reason. Returns the trimmed reason, or null when cancelled.
  Future<String?> _askPrankReason() async {
    final report = widget.report;
    var preview =
        'The sender has no app account, so no warning or strike will be given.';

    if (report.hasAppUser) {
      try {
        final account = await ref
            .read(reporterRepositoryProvider)
            .watchReporterAccount(report.userID)
            .first;

        preview = _strikePreview(account);
      } catch (e) {
        debugPrint('[PRANK] could not read the reporter: $e');
        preview =
            'Could not check this sender\'s earlier prank reports. A 1st '
            'prank report suspends reporting for 3 days; a 2nd for 14 '
            'days, a 3rd for 30 days, and a 4th bans it.';
      }
    }

    if (!mounted) return null;

    return showAppDialog<String>(
      context: context,
      builder: (_) => _PrankReasonDialog(
        referenceNumber: report.referenceNumber,
        preview: preview,
      ),
    );
  }

  String _strikePreview(ReporterAccount? account) {
    if (account == null) {
      return 'The sender has no app account, so no warning or strike will be '
          'given.';
    }

    if (account.lockedForPranks) {
      return 'This sender\'s online reporting is already restricted for '
          'prank reports. This flag will be added to their record.';
    }

    final next = account.prankStrikes + 1;

    if (next >= 4) {
      return 'This will be strike $next for this sender: their online '
          'reporting will be banned until a Super Admin lifts it.';
    }

    final days = switch (next) { 1 => 3, 2 => 14, _ => 30 };

    return 'This will be strike $next for this sender: their online '
        'reporting will be suspended for $days days.';
  }

  String _successMessage(PrankFlagResult result) {
    final base = switch (result.outcome) {
      PrankFlagOutcome.warned =>
        'Flagged as prank. This is the reporter\'s 1st prank report, so '
            'their online reporting is suspended for 3 days.',
      PrankFlagOutcome.suspended =>
        'Flagged as prank. This is prank report #${result.strikeCount}, so the '
            'reporter\'s online reporting is suspended for '
            '${switch (result.strikeCount) { 1 => 3, 2 => 14, _ => 30 }} days. Their reports are '
            'held out of Live Incidents and Reports while it lasts.',
      PrankFlagOutcome.banned =>
        'Flagged as prank. This is prank report #${result.strikeCount}, so the '
            'reporter\'s online reporting has been banned. Their reports are '
            'held out of Live Incidents and Reports.',
      PrankFlagOutcome.restored =>
        'Prank flag removed. The reporter\'s online reporting was restored.',
      PrankFlagOutcome.unflagged => 'Prank flag removed.',
      PrankFlagOutcome.unchanged =>
        'This report was already ${result.isPrank ? 'flagged' : 'unflagged'}.',
      PrankFlagOutcome.none => result.isPrank
          ? 'Flagged as prank. The reporter has no account, so no warning '
              'was issued.'
          : 'Prank flag removed.',
    };

    return result.authSynced
        ? base
        : '$base The reporter\'s session could not be updated '
            'automatically; please contact an administrator.';
  }

  String _errorMessage(FirebaseFunctionsException e) {
    switch (e.code) {
      case 'permission-denied':
        return e.message ?? 'You are not allowed to flag this report.';
      case 'not-found':
        return 'This report no longer exists.';
      case 'unauthenticated':
        return 'Your session has expired. Please sign in again.';
      case 'unavailable':
      case 'deadline-exceeded':
        return 'Could not reach the server. Check your connection and retry.';
      default:
        return 'Could not update the prank flag. Please try again.';
    }
  }

  void _show(
    ScaffoldMessengerState messenger,
    String message, {
    required bool isError,
  }) {
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          backgroundColor: isError ? Colors.red : Colors.green,
          behavior: SnackBarBehavior.floating,
          duration: Duration(seconds: isError ? 7 : 5),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final isPrank = widget.report.isPrank;

    final accent = isPrank ? AppColors.priorityHigh : AppColors.priorityMedium;
    final background =
        isPrank ? AppColors.priorityHighBg : AppColors.priorityMediumBg;

    if (widget.inline) {
      return OutlinedButton.icon(
        onPressed: _busy ? null : _toggle,
        style: OutlinedButton.styleFrom(
          foregroundColor: accent,
          backgroundColor: isPrank ? Colors.white : background,
          side: BorderSide(color: accent),
          minimumSize: const Size(0, 44),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        ),
        icon: _busy
            ? SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(strokeWidth: 2, color: accent),
              )
            : Icon(isPrank ? Icons.undo : Icons.flag_outlined, size: 18),
        label: Text(
          _busy
              ? 'Updating…'
              : isPrank
                  ? 'Remove Prank Flag'
                  : 'Flag as Prank Report',
        ),
      );
    }

    return Container(
      width: double.infinity,
      color: isPrank ? background : null,
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 12,
        runSpacing: 8,
        children: [
          if (isPrank)
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.report_gmailerrorred, size: 18, color: accent),
                const SizedBox(width: 8),
                Text(
                  'This report is flagged as a PRANK',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: accent,
                  ),
                ),
                if (widget.report.prankFlaggedAt != null) ...[
                  const SizedBox(width: 8),
                  Text(
                    DateFormat('d MMM y, h:mm a')
                        .format(widget.report.prankFlaggedAt!.toLocal()),
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppColors.text2,
                    ),
                  ),
                ],
              ],
            )
          else
            const Text(
              'Not a real emergency? You can flag it as a prank.',
              style: TextStyle(fontSize: 12, color: AppColors.text2),
            ),
          if (isPrank)
            FilledButton.icon(
              onPressed: () => showPrankDisputeDialog(context, widget.report),
              style: FilledButton.styleFrom(backgroundColor: accent),
              icon: const Icon(Icons.gavel_outlined, size: 16),
              label: const Text('View Dispute'),
            ),
          if (widget.editable)
            OutlinedButton.icon(
              onPressed: _busy ? null : _toggle,
              style: OutlinedButton.styleFrom(
                foregroundColor: accent,
                backgroundColor: isPrank ? Colors.white : background,
                side: BorderSide(color: accent),
              ),
              icon: _busy
                  ? SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: accent,
                      ),
                    )
                  : Icon(
                      isPrank ? Icons.undo : Icons.flag_outlined,
                      size: 16,
                    ),
              label: Text(
                _busy
                    ? 'Updating…'
                    : isPrank
                        ? 'Remove Prank Flag'
                        : 'Flag as Prank Report',
              ),
            ),
        ],
      ),
    );
  }
}

/// Confirmation for flagging a prank: what the flag will do to the sender
/// (see [preview]) and a required reason. Pops the trimmed reason, or null.
class _PrankReasonDialog extends StatefulWidget {
  final String referenceNumber;
  final String preview;

  const _PrankReasonDialog({
    required this.referenceNumber,
    required this.preview,
  });

  @override
  State<_PrankReasonDialog> createState() => _PrankReasonDialogState();
}

class _PrankReasonDialogState extends State<_PrankReasonDialog> {
  final _reason = TextEditingController();

  @override
  void initState() {
    super.initState();
    _reason.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final trimmed = _reason.text.trim();

    return AppDialogShell(
      title: 'Flag this report as a prank?',
      size: AppDialogSize.compact,
      icon: DialogTone.warning.icon,
      iconColor: DialogTone.warning.color,
      onClose: () => Navigator.of(context).pop(),
      actions: [
        DialogButton.quiet(
          label: 'No, Keep Report',
          onPressed: () => Navigator.of(context).pop(),
        ),
        DialogButton(
          label: 'Yes, Flag as Prank',
          tone: DialogTone.warning,
          onPressed: trimmed.isEmpty
              ? null
              : () => Navigator.of(context).pop(trimmed),
        ),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Report ${widget.referenceNumber} will be flagged as a prank (a '
            'fake or false report).',
            softWrap: true,
            style: const TextStyle(
              fontSize: 14.5,
              height: 1.5,
              color: AppColors.text1,
            ),
          ),
          const SizedBox(height: 12),
          Text(
            widget.preview,
            softWrap: true,
            style: const TextStyle(
              fontSize: 14.5,
              height: 1.5,
              fontWeight: FontWeight.w700,
              color: AppColors.text1,
            ),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _reason,
            autofocus: true,
            maxLength: 500,
            maxLines: 3,
            minLines: 2,
            decoration: const InputDecoration(
              labelText: 'Reason (required)',
              hintText: 'e.g. The caller admitted it was a test',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 4),
          const Text(
            'Flagged it by mistake? You can undo this at any time with '
            '"Remove Prank Flag".',
            softWrap: true,
            style: TextStyle(fontSize: 12, color: AppColors.text2),
          ),
        ],
      ),
    );
  }
}

/// One chip per service involved, with its live status. The dispatcher's own
/// service is outlined; the others come from the report's published
/// `serviceStatuses`. The full detail is in "Service Response Statuses".
class _ServicesRow extends StatelessWidget {
  final ReportModel report;

  const _ServicesRow({required this.report});

  @override
  Widget build(BuildContext context) {
    final entries = report.serviceStatusEntries;

    if (entries.length < 2 && report.response == null) {
      return const SizedBox.shrink();
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 8,
        runSpacing: 6,
        children: [
          const Text(
            'Services Involved:',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w500,
              color: AppColors.text2,
            ),
          ),
          for (final entry in entries) _serviceChip(entry, entries),
        ],
      ),
    );
  }

  Widget _serviceChip(
    ServiceStatusSummary entry,
    List<ServiceStatusSummary> all,
  ) {
    final status = entry.status;
    final label = StringBuffer(entry.serviceType.label);

    if (entry.isPrimary) {
      label.write(' (main service)');
    } else if (all.where((e) => e.serviceType == entry.serviceType).length > 1) {
      // Another station of the same service: tell the two chips apart.
      label.write(' (additional station)');
    }
    if (status != null) label.write(' · ${serviceStatusLabel(status)}');
    if (entry.isOwn && entry.isUnrouted) {
      label.write(' · waiting to be assigned to a station');
    }

    return Tooltip(
      message: entry.isOwn
          ? 'This is the part your station handles'
          : status == null
              ? 'This service has not reported its progress yet'
              : 'Handled by another station',
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: entry.isOwn ? Colors.white : AppColors.dashBg,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(
            color: entry.isOwn ? AppColors.brand : AppColors.border,
          ),
        ),
        child: Text(
          label.toString(),
          style: TextStyle(
            fontSize: 12,
            fontWeight: entry.isOwn ? FontWeight.w700 : FontWeight.w500,
            color: AppColors.text1,
          ),
        ),
      ),
    );
  }
}

/// Confirms, runs a response action (close / reopen), and reports the result.
/// A `false` result means the response moved on in the meantime.
Future<void> _runResponseAction(
  BuildContext context,
  WidgetRef ref, {
  required String title,
  required String message,
  required String confirmLabel,
  required String successMessage,
  required Future<bool> Function(ReportViewModel vm) action,
}) async {
  final messenger = ScaffoldMessenger.of(context);

  final confirmed = await showConfirmDialog(
    context,
    title: title,
    message: message,
    confirmLabel: confirmLabel,
  );

  if (!confirmed) return;

  try {
    final done = await action(ref.read(reportProvider.notifier));

    messenger.showSnackBar(SnackBar(
      content: Text(done
          ? successMessage
          : 'This report was already updated by someone else, so nothing was changed.'),
    ));
  } on ResponderUnavailableException catch (e) {
    messenger.showSnackBar(SnackBar(content: Text(e.message)));
  } catch (e) {
    debugPrint('[REPORTS] Response action failed: $e');
    messenger.showSnackBar(
      const SnackBar(content: Text('Could not update the report. Please try again.')),
    );
  }
}

/// Fixed text shown as the "Recommended Priority". It is display-only and
/// not derived from the report.
const _recommendedPriority = ReportPriorityEnum.high;

/// Header priority row:
///
///   Recommended Priority: [High]  |  Set Priority: [ <current> ▾ ]
///
/// The dropdown is a PopupMenuButton over every [ReportPriorityEnum] value;
/// picking one writes the report's `priority` through
/// ReportViewModel.updatePriority (a partial Firestore update). When
/// [editable] is false (Reports tab) the second half is a read-only
/// "Priority: [current]" chip instead.
class _PrioritySelector extends ConsumerStatefulWidget {
  final ReportModel report;
  final bool editable;

  const _PrioritySelector({required this.report, required this.editable});

  @override
  ConsumerState<_PrioritySelector> createState() => _PrioritySelectorState();
}

class _PrioritySelectorState extends ConsumerState<_PrioritySelector> {
  bool _saving = false;

  Future<void> _changePriority(ReportPriorityEnum priority) async {
    if (priority == widget.report.priority) return;

    // Grab everything that needs `context`/`ref` before the first await.
    final messenger = ScaffoldMessenger.of(context);
    final viewModel = ref.read(reportProvider.notifier);

    setState(() => _saving = true);

    try {
      await viewModel.updatePriority(widget.report.reportID, priority);
    } catch (_) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Failed to update priority.')),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final current = widget.report.priority;

    return Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 12,
      runSpacing: 8,
      children: [
        _Labeled(
          label: 'Suggested Priority:',
          child: _PriorityPill(priority: _recommendedPriority),
        ),
        const SizedBox(
          height: 18,
          child: VerticalDivider(width: 1, color: AppColors.border),
        ),
        if (widget.editable)
          _Labeled(
            label: 'Change Priority:',
            child: PopupMenuButton<ReportPriorityEnum>(
              tooltip: 'Set priority',
              enabled: !_saving,
              initialValue: current,
              onSelected: _changePriority,
              itemBuilder: (context) => [
                for (final priority in ReportPriorityEnum.values)
                  PopupMenuItem(
                    value: priority,
                    child: Row(
                      children: [
                        Icon(
                          Icons.flag,
                          size: 14,
                          color: priorityColor(priority),
                        ),
                        const SizedBox(width: 8),
                        Text(priorityLabel(priority)),
                      ],
                    ),
                  ),
              ],
              child: _PriorityPill(
                priority: current,
                showDropdownArrow: true,
                saving: _saving,
              ),
            ),
          )
        else
          _Labeled(
            label: 'Priority:',
            child: _PriorityPill(priority: current),
          ),
      ],
    );
  }
}

/// "Type of Fire" as a dropdown (a PopupMenuButton over every FireTypeEnum
/// value, like the priority selector). Picking one writes only the report's
/// `fireType` through ReportViewModel.updateFireType; the live report stream
/// then refreshes this dialog and the tables. A report filed without a fire
/// type shows "Not specified" until a dispatcher picks one.
class _FireTypeEditor extends ConsumerStatefulWidget {
  final ReportModel report;

  const _FireTypeEditor({required this.report});

  @override
  ConsumerState<_FireTypeEditor> createState() => _FireTypeEditorState();
}

class _FireTypeEditorState extends ConsumerState<_FireTypeEditor> {
  bool _saving = false;

  Future<void> _change(FireTypeEnum type) async {
    if (type == widget.report.fireType) return;

    // Grab everything that needs `context`/`ref` before the first await.
    final messenger = ScaffoldMessenger.of(context);
    final viewModel = ref.read(reportProvider.notifier);

    setState(() => _saving = true);

    try {
      await viewModel.updateFireType(widget.report.reportID, type);

      messenger.showSnackBar(
        SnackBar(content: Text('Fire type changed to ${type.label}.')),
      );
    } catch (_) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Failed to update the fire type.')),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final current = widget.report.fireType;

    return Align(
      alignment: Alignment.centerLeft,
      child: PopupMenuButton<FireTypeEnum>(
        tooltip: 'Correct the fire type',
        enabled: !_saving,
        initialValue: current,
        onSelected: _change,
        itemBuilder: (context) => [
          for (final type in FireTypeEnum.values)
            PopupMenuItem(value: type, child: Text(type.label)),
        ],
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            border: Border.all(color: AppColors.border),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                current?.label ?? 'Not specified',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  fontStyle: current == null ? FontStyle.italic : FontStyle.normal,
                  color: current == null ? AppColors.text2 : AppColors.text1,
                ),
              ),
              const SizedBox(width: 6),
              if (_saving)
                const SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              else
                const Icon(Icons.arrow_drop_down, size: 18, color: AppColors.text2),
            ],
          ),
        ),
      ),
    );
  }
}

/// Picture, name and verification badge of the reporter.
/// Shown for a reporter address that is empty, or a guest with no account.
const _notProvided = 'Not provided';

/// One-line reminder under the reporter details that name, contact number and
/// address are the copy taken when the report was filed. It stays the same
/// while the incident is open and after it is resolved, so a later edit of the
/// live profile does not change this report.
class _SnapshotNote extends StatelessWidget {
  final ReporterSnapshot snapshot;

  const _SnapshotNote({required this.snapshot});

  @override
  Widget build(BuildContext context) {
    const style = TextStyle(fontSize: 12, height: 1.4, color: AppColors.text2);

    // The profile as the reporter last edited it before filing, when known;
    // otherwise the moment it was verified.
    final edited = snapshot.profileUpdatedAt;
    final at = edited ?? snapshot.verifiedAt;
    final when = at == null ? '' : ' on ${DateFormat.yMMMd().format(at)}';

    final lead = snapshot.isCreationCapture
        ? 'Details saved from the reporter\'s profile when this report was '
            'filed (profile last updated$when).'
        : edited != null
            ? 'Details saved from the reporter\'s updated profile$when.'
            : 'Details saved from the verified profile$when.';

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Icon(Icons.lock_outline, size: 14, color: AppColors.text2),
        const SizedBox(width: 6),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '$lead Later profile edits do not change this report, '
                'even after it is resolved.',
                style: style,
              ),
              if (edited != null) UpdatedAgoText(time: edited, style: style),
            ],
          ),
        ),
      ],
    );
  }
}

/// Shown when an app-user report has no saved copy (it predates snapshots, or
/// the copy is still being written): the details come from the live profile
/// and can change, which the reader should know.
class _LiveProfileNote extends StatelessWidget {
  const _LiveProfileNote();

  @override
  Widget build(BuildContext context) {
    return const Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(Icons.info_outline, size: 14, color: AppColors.text3),
        SizedBox(width: 6),
        Expanded(
          child: Text(
            'No saved copy of the profile exists for this report, so '
            'these details come from the reporter\'s current profile.',
            style: TextStyle(fontSize: 12, height: 1.4, color: AppColors.text3),
          ),
        ),
      ],
    );
  }
}

/// The reporter's address plus a one-line reminder that it is where the
/// reporter is registered, not where the emergency is. Missing values read
/// "Not provided" in a muted style.
class _ReporterAddressValue extends StatelessWidget {
  final String text;
  final bool provided;

  const _ReporterAddressValue({required this.text, required this.provided});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        SelectableText(
          text,
          style: TextStyle(
            fontSize: 14,
            height: 1.45,
            fontStyle: provided ? FontStyle.normal : FontStyle.italic,
            color: provided ? AppColors.text1 : AppColors.text2,
          ),
        ),
        const SizedBox(height: 2),
        const Text(
          'Where the reporter is registered. Not the incident location.',
          softWrap: true,
          style: TextStyle(fontSize: 11, color: AppColors.text3),
        ),
      ],
    );
  }
}

class _ReporterHeader extends StatelessWidget {
  final String userID;
  final String name;

  /// The profile copy taken when the report was filed; its picture is the one
  /// shown, whatever the reporter's live picture is now.
  final ReporterSnapshot? snapshot;

  const _ReporterHeader({
    required this.userID,
    required this.name,
    this.snapshot,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        ReporterAvatar(
          userID: userID,
          name: name,
          radius: 30,
          snapshot: snapshot,
        ),
        const SizedBox(width: 16),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Reporter Name',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                  color: AppColors.text2,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                name,
                softWrap: true,
                style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                  color: AppColors.text1,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                runSpacing: 4,
                children: [
                  const Text(
                    'Account Status:',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                      color: AppColors.text2,
                    ),
                  ),
                  ReporterVerificationBadge(userID: userID),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _Labeled extends StatelessWidget {
  final String label;
  final Widget child;

  const _Labeled({required this.label, required this.child});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label,
          style: const TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w500,
            color: AppColors.text2,
          ),
        ),
        const SizedBox(width: 6),
        child,
      ],
    );
  }
}

class _PriorityPill extends StatelessWidget {
  final ReportPriorityEnum priority;
  final bool showDropdownArrow;
  final bool saving;

  const _PriorityPill({
    required this.priority,
    this.showDropdownArrow = false,
    this.saving = false,
  });

  @override
  Widget build(BuildContext context) {
    final color = priorityColor(priority);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: priorityBackgroundColor(priority),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (saving)
            SizedBox(
              width: 10,
              height: 10,
              child: CircularProgressIndicator(strokeWidth: 1.5, color: color),
            )
          else
            Icon(Icons.flag, size: 12, color: color),
          const SizedBox(width: 4),
          Text(
            priorityLabel(priority),
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: color,
            ),
          ),
          if (showDropdownArrow) ...[
            const SizedBox(width: 2),
            Icon(Icons.arrow_drop_down, size: 14, color: color),
          ],
        ],
      ),
    );
  }
}

/// One pre-call guidance question with its Yes / No answer.
class _GuidanceRow extends StatelessWidget {
  final String question;
  final bool answer;

  const _GuidanceRow({required this.question, required this.answer});

  @override
  Widget build(BuildContext context) {
    final color = answer ? const Color(0xFF15803D) : AppColors.text2;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: [
          Expanded(
            child: Text(
              question,
              style: const TextStyle(fontSize: 14, height: 1.4, color: AppColors.text1),
            ),
          ),
          const SizedBox(width: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(999),
            ),
            child: Text(
              answer ? 'Yes' : 'No',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: color,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Generic key/value block for models whose fields aren't known here
/// (guidance answers, victims). Values go through [_formatAnswerValue] so
/// booleans read as Yes / No.
class _MapBlock extends StatelessWidget {
  final Map<String, dynamic> entries;

  const _MapBlock({required this.entries});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.dashBg,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final entry in entries.entries)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: SelectableText(
                '${_humanize(entry.key)}: ${_formatAnswerValue(entry.value)}',
                style: const TextStyle(fontSize: 13.5, height: 1.4, color: AppColors.text1),
              ),
            ),
        ],
      ),
    );
  }
}

// ─── Helpers ───────────────────────────────────────────────────────────────

/// "onScene" -> "On Scene", "pending" -> "Pending", "quick" -> "Quick".
String _humanize(String value) {
  if (value.isEmpty) return value;

  final spaced = value.replaceAllMapped(
    RegExp(r'([a-z])([A-Z])'),
    (m) => '${m[1]} ${m[2]}',
  );

  return toTitleCase(spaced);
}

/// Display formatter for answer values in [_MapBlock].
/// bool / 'true' / 'false' (any case, trimmed) -> Yes / No,
/// null or blank -> '—', lists are formatted item by item.
String _formatAnswerValue(dynamic value) {
  if (value == null) return '—';

  if (value is bool) return value ? 'Yes' : 'No';

  if (value is String) {
    final trimmed = value.trim();
    switch (trimmed.toLowerCase()) {
      case 'true':
        return 'Yes';
      case 'false':
        return 'No';
    }
    return trimmed.isEmpty ? '—' : trimmed;
  }

  if (value is Iterable) {
    if (value.isEmpty) return '—';
    return value.map(_formatAnswerValue).join(', ');
  }

  return value.toString();
}

String _formatDate(DateTime date) {
  final d = date.toLocal();

  String two(int n) => n.toString().padLeft(2, '0');

  return '${d.year}-${two(d.month)}-${two(d.day)} '
      '${two(d.hour)}:${two(d.minute)}';
}