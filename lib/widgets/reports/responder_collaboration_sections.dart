import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '/enum/report_status.dart';
import '/models/dispatch_note.dart';
import '/models/report_attachment_model.dart';
import '/models/responder_attachment.dart';
import '/models/responder_note.dart';
import '/models/response_model.dart';
import '/models/service_status_summary.dart';
import '/utils/app_colors.dart';
import '/utils/epoch_millis.dart';
import '/utils/file_actions.dart';
import '/utils/response_time.dart';
import '/utils/snackbar_helper.dart';
import '/widgets/admin/department_chip.dart';
import '/widgets/common/app_dialog.dart';
import '/widgets/common/dialog_kit.dart';
import '/widgets/reports/report_media_section.dart';

// ─────────────────────────────────────────────────────────────────────────────
// The three live sections of the dispatcher's report dialog:
//
//   * ServiceStatusesSection      every service's progress on the incident
//   * ResponderNotesSection       the responder's notes, as a timeline
//   * ResponderAttachmentsSection the responder's uploads, with preview
//
// They are plain widgets fed from the ReportModel the dialog already watches
// (reportByIdProvider). That stream listens to this station's response and to
// the report document, so a new note, upload or status change re-renders the
// open dialog at once. No extra listener is needed.
// ─────────────────────────────────────────────────────────────────────────────

String _time(DateTime? date) =>
    date == null ? '' : date.millisecondsSinceEpoch.toReadableDateTime();

/// Plain-language name of a response status.
String serviceStatusLabel(ReportStatus status) {
  switch (status) {
    case ReportStatus.pending:
      return 'Waiting to be accepted';
    case ReportStatus.accepted:
      return 'Accepted';
    case ReportStatus.dispatched:
      return 'Responder on the way';
    case ReportStatus.onScene:
      return 'Responder on scene';
    case ReportStatus.resolved:
      return 'Resolved';
  }
}

DialogTone serviceStatusTone(ReportStatus status) {
  switch (status) {
    case ReportStatus.pending:
      return DialogTone.warning;
    case ReportStatus.resolved:
      return DialogTone.success;
    case ReportStatus.accepted:
    case ReportStatus.dispatched:
    case ReportStatus.onScene:
      return DialogTone.info;
  }
}

IconData _statusIcon(ReportStatus status) {
  switch (status) {
    case ReportStatus.pending:
      return Icons.hourglass_empty;
    case ReportStatus.accepted:
      return Icons.check_circle_outline;
    case ReportStatus.dispatched:
      return Icons.local_shipping_outlined;
    case ReportStatus.onScene:
      return Icons.place_outlined;
    case ReportStatus.resolved:
      return Icons.done_all;
  }
}

class _EmptyHint extends StatelessWidget {
  const _EmptyHint(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.dashBg,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AppColors.border),
      ),
      child: Text(
        text,
        softWrap: true,
        style: const TextStyle(fontSize: 14, height: 1.45, color: AppColors.text2),
      ),
    );
  }
}

// ─── 1. Service Response Statuses ───────────────────────────────────────────

class ServiceStatusesSection extends StatelessWidget {
  const ServiceStatusesSection({
    super.key,
    required this.entries,
    required this.stationNames,
  });

  /// From ReportModel.serviceStatusEntries.
  final List<ServiceStatusSummary> entries;

  /// Station id -> name (the emergencyServices collection).
  final Map<String, String> stationNames;

  @override
  Widget build(BuildContext context) {
    return DialogSection(
      title: 'Service Response Statuses',
      description: 'How far along every service is on this incident. This '
          'list updates by itself while the window is open.',
      icon: Icons.groups_outlined,
      child: Column(
        children: [
          for (final entry in entries)
            _ServiceStatusCard(entry: entry, stationNames: stationNames),
        ],
      ),
    );
  }
}

class _ServiceStatusCard extends StatelessWidget {
  const _ServiceStatusCard({required this.entry, required this.stationNames});

  final ServiceStatusSummary entry;
  final Map<String, String> stationNames;

  @override
  Widget build(BuildContext context) {
    final status = entry.status;

    final station = entry.isUnrouted
        ? 'Waiting to be assigned to a station'
        : entry.serviceID.isEmpty
            ? ''
            : (stationNames[entry.serviceID] ?? entry.serviceID);

    final unit = entry.assignedUnitLabel;

    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: entry.isOwn ? Colors.white : AppColors.dashBg,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: entry.isOwn ? AppColors.brand : AppColors.border,
          width: entry.isOwn ? 1.5 : 1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 10,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              DepartmentChip(type: entry.serviceType),
              if (entry.isPrimary)
                const Text(
                  'Main service',
                  style: TextStyle(fontSize: 12, color: AppColors.text2),
                ),
              if (entry.isOwn)
                const DialogStatusBadge(
                  label: 'Your station',
                  tone: DialogTone.info,
                  icon: Icons.home_work_outlined,
                ),
              if (status == null)
                const Tooltip(
                  message: 'This service has not reported its progress yet. It '
                      'will appear here as soon as it does.',
                  child: DialogStatusBadge(
                    label: 'Status not available yet',
                    icon: Icons.hourglass_empty,
                  ),
                )
              else
                DialogStatusBadge(
                  label: serviceStatusLabel(status),
                  tone: serviceStatusTone(status),
                  icon: _statusIcon(status),
                ),
            ],
          ),
          const SizedBox(height: 14),
          DialogFieldGrid(
            minColumnWidth: 220,
            children: [
              DialogField(label: 'Station', value: station),
              DialogField(
                label: entry.assignedPartnerName.isEmpty
                    ? 'Assigned Responder'
                    : 'Assigned Unit',
                value: unit.isEmpty ? 'No one assigned yet' : unit,
              ),
            ],
          ),
          if (!entry.isOwn && entry.updatedAt != null) ...[
            const SizedBox(height: 10),
            Text(
              'Last update: ${_time(entry.updatedAt)}',
              style: const TextStyle(fontSize: 12, color: AppColors.text2),
            ),
          ],
        ],
      ),
    );
  }
}

// ─── 2. Responder Notes ─────────────────────────────────────────────────────

class ResponderNotesSection extends StatelessWidget {
  const ResponderNotesSection({
    super.key,
    required this.response,
    this.description,
  });

  /// This station's live response.
  final ResponseModel response;

  /// Replaces the default line under the title. The Super Admin passes its
  /// own, because there the notes are not "at your station".
  final String? description;

  @override
  Widget build(BuildContext context) {
    final notes = response.notes;

    return DialogSection(
      title: 'Responder Notes (${notes.length})',
      description: description ??
          'Notes written from the field by the responder at your '
              'station, oldest first. New notes appear here by themselves.',
      icon: Icons.sticky_note_2_outlined,
      child: notes.isEmpty
          ? _EmptyHint(
              response.hasResponder
                  ? 'The responder has not written any notes yet.'
                  : 'Notes will appear here once a responder is assigned and '
                      'writes one.',
            )
          : Column(
              children: [
                for (var i = 0; i < notes.length; i++)
                  _NoteTile(note: notes[i], isLast: i == notes.length - 1),
              ],
            ),
    );
  }
}

class _NoteTile extends StatelessWidget {
  const _NoteTile({required this.note, required this.isLast});

  final ResponderNote note;
  final bool isLast;

  @override
  Widget build(BuildContext context) {
    final name = note.authorName.isEmpty ? 'Responder' : note.authorName;
    final initial = String.fromCharCode(name.runes.first).toUpperCase();

    // The timeline is a left border running down the notes, with each
    // author's initial sitting on top of it.
    return Stack(
      children: [
        Container(
          width: double.infinity,
          constraints: const BoxConstraints(minHeight: 32),
          margin: const EdgeInsets.only(left: 16),
          padding: EdgeInsets.only(left: 28, bottom: isLast ? 0 : 18),
          decoration: BoxDecoration(
            border: isLast
                ? null
                : const Border(
                    left: BorderSide(color: AppColors.border, width: 2),
                  ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 10,
                runSpacing: 2,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    name,
                    softWrap: true,
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: AppColors.text1,
                    ),
                  ),
                  if (note.createdAt != null)
                    Text(
                      _time(note.createdAt),
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppColors.text2,
                      ),
                    ),
                  if (note.isEdited)
                    Text(
                      note.editedAt == null
                          ? 'Edited'
                          : 'Edited ${_time(note.editedAt)}',
                      style: const TextStyle(
                        fontSize: 12,
                        fontStyle: FontStyle.italic,
                        color: AppColors.text2,
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 6),
              DialogTextBlock(note.text),
            ],
          ),
        ),
        Positioned(
          left: 0,
          top: 0,
          child: CircleAvatar(
            radius: 16,
            backgroundColor: const Color(0xFFE8EEF7),
            child: Text(
              initial,
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: AppColors.brand,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

// ─── 2b. Dispatch Notes / Instructions ──────────────────────────────────────

/// The dispatcher's notes on this response (saved as `dispatchNotes`): the
/// instruction written in the "Assign a Responder" dialog plus every note
/// added later. Appears at once for the responder and for every other dialog
/// that watches the response.
///
/// [composer], when given, is the "add a note" box shown under the timeline.
/// The dispatcher's dialog passes it while the response is open; read-only
/// views (Super Admin, resolved reports) leave it out.
class DispatchInstructionsSection extends StatelessWidget {
  const DispatchInstructionsSection({
    super.key,
    required this.response,
    this.composer,
  });

  final ResponseModel response;
  final Widget? composer;

  @override
  Widget build(BuildContext context) {
    final notes = response.dispatchInstructions;

    final timeline = notes.isEmpty
        ? const _EmptyHint('No dispatcher notes on this response yet.')
        : Column(
            children: [
              for (final note in notes) _DispatchNoteTile(note: note),
            ],
          );

    return DialogSection(
      title: 'Dispatcher Notes (${notes.length})',
      description: 'Instructions and updates from the dispatcher, oldest '
          'first.',
      icon: Icons.assignment_outlined,
      child: composer == null
          ? timeline
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                timeline,
                const SizedBox(height: 4),
                composer!,
              ],
            ),
    );
  }
}

class _DispatchNoteTile extends StatelessWidget {
  const _DispatchNoteTile({required this.note});

  final DispatchNote note;

  @override
  Widget build(BuildContext context) {
    final author = note.authorName.isEmpty ? 'Dispatcher' : note.authorName;

    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: AppColors.brand.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(8),
        border: const Border(
          left: BorderSide(color: AppColors.brand, width: 4),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 10,
            runSpacing: 2,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                author,
                softWrap: true,
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: AppColors.text1,
                ),
              ),
              if (note.createdAt != null)
                Text(
                  _time(note.createdAt),
                  style: const TextStyle(fontSize: 12, color: AppColors.text2),
                ),
            ],
          ),
          if (note.responderName.isNotEmpty) ...[
            const SizedBox(height: 2),
            Text(
              'For: ${note.responderName}',
              softWrap: true,
              style: const TextStyle(fontSize: 12, color: AppColors.text2),
            ),
          ],
          const SizedBox(height: 6),
          SelectableText(
            note.text,
            style: const TextStyle(
              fontSize: 14,
              height: 1.45,
              color: AppColors.text1,
            ),
          ),
        ],
      ),
    );
  }
}

// ─── 2c. One service's full response (Super Admin) ──────────────────────────

/// The Super Admin has no station of their own, so instead of "your notes"
/// they get one card per service involved: status, station, responder, the
/// time line, the dispatcher's instructions and the responder's notes. It is
/// built from the same sections the dispatcher sees, so the two dialogs read
/// the same.
class ServiceResponseDetailCard extends StatelessWidget {
  const ServiceResponseDetailCard({
    super.key,
    required this.response,
    required this.stationNames,
  });

  final ResponseModel response;

  /// Station id -> name (the emergencyServices collection).
  final Map<String, String> stationNames;

  @override
  Widget build(BuildContext context) {
    final station = response.serviceID.isEmpty
        ? (response.isUnrouted
            ? 'Not yet assigned to a station. Needs to be re-routed.'
            : '')
        : (stationNames[response.serviceID] ?? response.serviceID);

    final primary = response.assignedResponderName.isNotEmpty
        ? response.assignedResponderName
        : response.assignedTo;
    final unit = primary.isEmpty
        ? 'No one assigned yet'
        : response.assignedPartnerName.isEmpty
            ? primary
            : '$primary & ${response.assignedPartnerName}';

    final dispatchedAt = response.dispatchedAt;
    final resolvedAt = response.resolvedAt;
    final timeToComplete = dispatchedAt != null &&
            resolvedAt != null &&
            !resolvedAt.isBefore(dispatchedAt)
        ? formatResponseTime(resolvedAt.difference(dispatchedAt))
        : 'N/A';

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: response.isUnrouted ? AppColors.warning : AppColors.border,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 10,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              DepartmentChip(type: response.serviceType),
              if (response.isPrimary)
                const Text(
                  'Main service',
                  style: TextStyle(fontSize: 12, color: AppColors.text2),
                ),
              DialogStatusBadge(
                label: serviceStatusLabel(response.status),
                tone: serviceStatusTone(response.status),
                icon: _statusIcon(response.status),
              ),
            ],
          ),
          const SizedBox(height: 14),
          DialogFieldGrid(
            minColumnWidth: 150,
            spacing: 16,
            runSpacing: 12,
            children: [
              DialogField(label: 'Station', value: station, wide: true),
              DialogField(
                label: response.assignedPartnerName.isEmpty
                    ? 'Assigned Responder'
                    : 'Assigned Unit',
                value: unit,
                emphasize: primary.isNotEmpty,
                wide: true,
              ),
              if (response.assignedVehicleID.isNotEmpty)
                DialogField(
                  label: 'Vehicle',
                  value: [
                    response.assignedVehicleName,
                    response.assignedVehiclePlate,
                  ].where((p) => p.isNotEmpty).join(' · '),
                ),
              if (response.hasCoResponders)
                DialogField(
                  label: 'Also Dispatched (Same Vehicle)',
                  value: response.coResponders
                      .map((c) => c.name.isEmpty ? c.id : c.name)
                      .join(', '),
                  wide: true,
                ),
              DialogField(label: 'Accepted', value: _time(response.acceptedAt)),
              DialogField(
                label: 'Responder Sent',
                value: _time(response.dispatchedAt),
              ),
              DialogField(
                label: 'Arrived at the Scene',
                value: _time(response.arrivedAt),
              ),
              DialogField(label: 'Finished', value: _time(response.resolvedAt)),
              DialogField(label: 'Time to Complete', value: timeToComplete),
            ],
          ),
          const SizedBox(height: 16),
          DispatchInstructionsSection(response: response),
          const SizedBox(height: 16),
          ResponderNotesSection(
            response: response,
            description: 'Notes written from the field by this service\'s '
                'responder, oldest first.',
          ),
          // Always shown, resolved or not: the files are part of the record
          // (and of the PDF export), so an empty list says so instead of
          // the section silently disappearing.
          const SizedBox(height: 16),
          ResponderAttachmentsSection(response: response),
        ],
      ),
    );
  }
}

// ─── 3. Responder Attachments ───────────────────────────────────────────────

class ResponderAttachmentsSection extends StatelessWidget {
  const ResponderAttachmentsSection({super.key, required this.response});

  /// This station's live response.
  final ResponseModel response;

  /// Uploads store the responder's id; show a name when one is known.
  Map<String, String> _names() {
    final names = <String, String>{};

    for (final note in response.notes) {
      if (note.authorID.isNotEmpty && note.authorName.isNotEmpty) {
        names[note.authorID] = note.authorName;
      }
    }

    if (response.assignedTo.isNotEmpty &&
        response.assignedResponderName.isNotEmpty) {
      names[response.assignedTo] = response.assignedResponderName;
    }

    return names;
  }

  @override
  Widget build(BuildContext context) {
    final files = response.attachments;
    final names = _names();

    return DialogSection(
      title: 'Responder Attachments (${files.length})',
      description: 'Photos, documents and recordings uploaded by the '
          'responder, newest first. New uploads appear here by themselves.',
      icon: Icons.attach_file,
      child: files.isEmpty
          ? const _EmptyHint('The responder has not uploaded any files yet.')
          : Column(
              children: [
                for (final file in files)
                  _AttachmentCard(
                    file: file,
                    uploaderName: names[file.uploadedBy] ??
                        (file.uploadedBy.isEmpty ? '' : 'Responder'),
                  ),
              ],
            ),
    );
  }
}

String _kindLabel(ResponderAttachmentKind kind) {
  switch (kind) {
    case ResponderAttachmentKind.image:
      return 'Photo';
    case ResponderAttachmentKind.video:
      return 'Video';
    case ResponderAttachmentKind.audio:
      return 'Recording';
    case ResponderAttachmentKind.pdf:
      return 'PDF document';
    case ResponderAttachmentKind.other:
      return 'File';
  }
}

IconData _kindIcon(ResponderAttachmentKind kind) {
  switch (kind) {
    case ResponderAttachmentKind.image:
      return Icons.image_outlined;
    case ResponderAttachmentKind.video:
      return Icons.videocam_outlined;
    case ResponderAttachmentKind.audio:
      return Icons.mic_none;
    case ResponderAttachmentKind.pdf:
      return Icons.picture_as_pdf_outlined;
    case ResponderAttachmentKind.other:
      return Icons.insert_drive_file_outlined;
  }
}

Future<void> _download(BuildContext context, ResponderAttachment file) async {
  final saved = await downloadUrl(
    file.url,
    file.fileName.isEmpty ? 'responder-file' : file.fileName,
  );

  if (!context.mounted || saved) return;

  SnackbarHelper.showWarning(
    context,
    'The file opened in a new tab instead. Use your browser\'s Save option '
    'there.',
    duration: const Duration(seconds: 6),
  );
}

/// Photos, recordings and videos preview inside the app. PDFs and other
/// files open in a new tab, where the browser shows (or saves) them.
void _preview(BuildContext context, ResponderAttachment file, String by) {
  final kind = file.kind;

  if (kind == ResponderAttachmentKind.pdf ||
      kind == ResponderAttachmentKind.other) {
    openUrlInNewTab(file.url);

    return;
  }

  showAppDialog<void>(
    context: context,
    builder: (dialogContext) => AppDialogShell(
      title: file.fileName.isEmpty ? _kindLabel(kind) : file.fileName,
      subtitle: [
        if (by.isNotEmpty) 'Uploaded by $by',
        if (file.uploadedAt != null) _time(file.uploadedAt),
      ].join('  ·  '),
      icon: _kindIcon(kind),
      iconColor: AppColors.active,
      size: AppDialogSize.wide,
      actions: [
        DialogButton.secondary(
          label: 'Download',
          icon: Icons.download_outlined,
          onPressed: () => _download(dialogContext, file),
        ),
        DialogButton(
          label: 'Close',
          onPressed: () => Navigator.of(dialogContext).pop(),
        ),
      ],
      child: kind == ResponderAttachmentKind.image
          ? Center(
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.sizeOf(dialogContext).height * 0.6,
                ),
                child: Image.network(
                  file.url,
                  fit: BoxFit.contain,
                  errorBuilder: (context, error, stackTrace) =>
                      const _EmptyHint(
                    'This photo could not be loaded. Try "Download" instead.',
                  ),
                ),
              ),
            )
          : NetworkMediaPlayer(
              key: ValueKey(file.url),
              isVideo: kind == ResponderAttachmentKind.video,
              maxVideoHeight: 320,
              allowFullScreen: false,
              attachment: ReportAttachment(
                url: file.url,
                name: file.fileName,
                kind: kind == ResponderAttachmentKind.video
                    ? AttachmentKind.video
                    : AttachmentKind.audio,
              ),
            ),
    ),
  );
}

class _AttachmentCard extends StatelessWidget {
  const _AttachmentCard({required this.file, required this.uploaderName});

  final ResponderAttachment file;
  final String uploaderName;

  @override
  Widget build(BuildContext context) {
    final kind = file.kind;

    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.dashBg,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _Thumbnail(
            file: file,
            onTap: () => _preview(context, file, uploaderName),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  file.fileName.isEmpty ? _kindLabel(kind) : file.fileName,
                  softWrap: true,
                  style: const TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w600,
                    color: AppColors.text1,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  [
                    _kindLabel(kind),
                    if (file.uploadedAt != null)
                      'Uploaded ${_time(file.uploadedAt)}',
                    if (uploaderName.isNotEmpty) 'by $uploaderName',
                  ].join('  ·  '),
                  softWrap: true,
                  style: const TextStyle(
                    fontSize: 12.5,
                    height: 1.4,
                    color: AppColors.text2,
                  ),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  children: [
                    DialogButton.secondary(
                      label: kind == ResponderAttachmentKind.pdf ||
                              kind == ResponderAttachmentKind.other
                          ? 'Open'
                          : 'Preview',
                      icon: Icons.visibility_outlined,
                      onPressed: () => _preview(context, file, uploaderName),
                    ),
                    DialogButton.quiet(
                      label: 'Download',
                      icon: Icons.download_outlined,
                      onPressed: () => _download(context, file),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Thumbnail extends StatelessWidget {
  const _Thumbnail({required this.file, required this.onTap});

  final ResponderAttachment file;
  final VoidCallback onTap;

  static const double _size = 84;

  @override
  Widget build(BuildContext context) {
    final kind = file.kind;

    final Widget icon = Container(
      width: _size,
      height: _size,
      color: Colors.white,
      alignment: Alignment.center,
      child: Icon(_kindIcon(kind), size: 34, color: AppColors.text2),
    );

    return Tooltip(
      message: 'Preview',
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: onTap,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: SizedBox(
            width: _size,
            height: _size,
            child: kind == ResponderAttachmentKind.image
                ? Image.network(
                    file.url,
                    fit: BoxFit.cover,
                    width: _size,
                    height: _size,
                    loadingBuilder: (context, child, progress) => progress == null
                        ? child
                        : const Center(
                            child: SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            ),
                          ),
                    errorBuilder: (context, error, stackTrace) {
                      debugPrint(
                        'ResponderAttachments: thumbnail failed '
                        '${file.url} — $error',
                      );

                      return icon;
                    },
                  )
                : icon,
          ),
        ),
      ),
    );
  }
}
