import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '/enum/prank_dispute_status.dart';
import '/models/admin/prank_dispute_model.dart';
import '/models/report_model.dart';
import '/providers/admin/prank_dispute_provider.dart';
import '/utils/app_colors.dart';
import '/viewmodels/prank_dispute_review_viewmodel.dart';
import '/widgets/common/app_dialog.dart';
import '/widgets/common/dialog_kit.dart';

/// Opens the reporter's dispute of [report]'s prank flag. A pending dispute
/// can be approved or rejected here, each with a required review note.
Future<void> showPrankDisputeDialog(BuildContext context, ReportModel report) {
  return showAppDialog<void>(
    context: context,
    builder: (_) => PrankDisputeDialog(report: report),
  );
}

class PrankDisputeDialog extends ConsumerWidget {
  final ReportModel report;

  const PrankDisputeDialog({super.key, required this.report});

  Future<void> _decide(
    BuildContext context,
    WidgetRef ref,
    PrankDispute dispute, {
    required bool approve,
  }) async {
    final messenger = ScaffoldMessenger.of(context);
    final viewModel = ref.read(prankDisputeReviewProvider.notifier);

    final note = await showAppDialog<String>(
      context: context,
      builder: (_) => _ReviewNoteDialog(
        approve: approve,
        referenceNumber: dispute.referenceNumber.isEmpty
            ? report.referenceNumber
            : dispute.referenceNumber,
      ),
    );

    if (note == null) return;

    final saved = await viewModel.decide(
      dispute.reportID,
      approve: approve,
      note: note,
    );

    final error = ref.read(prankDisputeReviewProvider).errorMessage;

    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          backgroundColor: saved ? Colors.green : Colors.red,
          content: Text(
            saved
                ? (approve
                    ? 'Dispute approved. The prank flag is being removed and '
                        'the reports will return to Live Incidents and Reports.'
                    : 'Dispute rejected. The prank flag stays.')
                : (error ?? 'Could not save the decision.'),
          ),
        ),
      );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(prankDisputeForReportProvider(report.reportID));
    final saving = ref.watch(prankDisputeReviewProvider).isSaving;
    final dispute = async.value;

    final close = DialogButton.quiet(
      label: 'Close',
      onPressed: saving ? null : () => Navigator.of(context).pop(),
    );

    final body = async.when(
      loading: () => const Padding(
        padding: EdgeInsets.symmetric(vertical: 32),
        child: Center(child: CircularProgressIndicator()),
      ),
      error: (_, _) => const _Message(
        'Could not load the dispute. You can only open the dispute of a '
        'report your station handles.',
      ),
      data: (d) => d == null
          ? const _Message(
              'The reporter has not filed a dispute for this report.',
            )
          : _DisputeBody(dispute: d),
    );

    return AppDialogShell(
      title: 'Prank Dispute',
      size: AppDialogSize.standard,
      icon: Icons.gavel_outlined,
      iconColor: AppColors.priorityHigh,
      referenceNumber: report.referenceNumber,
      closeEnabled: !saving,
      onClose: () => Navigator.of(context).pop(),
      actions: [
        close,
        if (dispute != null && dispute.isPending) ...[
          DialogButton.secondary(
            label: 'Reject',
            tone: DialogTone.danger,
            busy: saving,
            onPressed:
                saving ? null : () => _decide(context, ref, dispute, approve: false),
          ),
          DialogButton(
            label: 'Approve',
            tone: DialogTone.success,
            busy: saving,
            onPressed:
                saving ? null : () => _decide(context, ref, dispute, approve: true),
          ),
        ],
      ],
      child: body,
    );
  }
}

class _Message extends StatelessWidget {
  final String text;

  const _Message(this.text);

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      softWrap: true,
      style: const TextStyle(fontSize: 14.5, height: 1.5, color: AppColors.text1),
    );
  }
}

class _DisputeBody extends StatelessWidget {
  final PrankDispute dispute;

  const _DisputeBody({required this.dispute});

  static final _format = DateFormat('MMM d, y h:mm a');

  @override
  Widget build(BuildContext context) {
    final tone = switch (dispute.status) {
      PrankDisputeStatusEnum.pending => DialogTone.warning,
      PrankDisputeStatusEnum.approved => DialogTone.success,
      PrankDisputeStatusEnum.rejected => DialogTone.danger,
    };

    return DialogSections(
      children: [
        DialogSection(
          title: 'Reporter\'s dispute',
          icon: Icons.chat_bubble_outline,
          trailing: _StatusChip(label: dispute.status.label, tone: tone),
          description: dispute.createdAt == null
              ? null
              : 'Filed ${_format.format(dispute.createdAt!.toLocal())}',
          child: Padding(
            padding: const EdgeInsets.only(top: 10),
            child: SelectableText(
              dispute.reason.isEmpty ? 'No reason was given.' : dispute.reason,
              style: const TextStyle(
                fontSize: 14.5,
                height: 1.5,
                color: AppColors.text1,
              ),
            ),
          ),
        ),
        if (dispute.status.isDecided)
          DialogSection(
            title: 'Review',
            icon: Icons.fact_check_outlined,
            child: Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _Line('Decision', dispute.status.label),
                  if (dispute.reviewedBy != null)
                    _Line('Reviewed by', dispute.reviewedBy!),
                  if (dispute.reviewedAt != null)
                    _Line(
                      'Reviewed on',
                      _format.format(dispute.reviewedAt!.toLocal()),
                    ),
                  if (dispute.reviewNote != null)
                    _Line('Review note', dispute.reviewNote!),
                ],
              ),
            ),
          )
        else
          const DialogSection(
            title: 'Decision',
            icon: Icons.info_outline,
            child: Padding(
              padding: EdgeInsets.only(top: 10),
              child: _Message(
                'Approve to remove the prank flag: this report and the '
                'sender\'s other pending reports return to Live Incidents and '
                'Reports. Reject to keep the flag.',
              ),
            ),
          ),
      ],
    );
  }
}

class _Line extends StatelessWidget {
  final String label;
  final String value;

  const _Line(this.label, this.value);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 110,
            child: Text(
              label,
              style: const TextStyle(fontSize: 13, color: AppColors.text2),
            ),
          ),
          Expanded(
            child: SelectableText(
              value,
              style: const TextStyle(
                fontSize: 14,
                height: 1.4,
                color: AppColors.text1,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _StatusChip extends StatelessWidget {
  final String label;
  final DialogTone tone;

  const _StatusChip({required this.label, required this.tone});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: tone.background,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 12.5,
          fontWeight: FontWeight.w700,
          color: tone.color,
        ),
      ),
    );
  }
}

/// Asks for the review note (required) before a decision is saved. Pops the
/// trimmed note, or null when cancelled.
class _ReviewNoteDialog extends StatefulWidget {
  final bool approve;
  final String referenceNumber;

  const _ReviewNoteDialog({
    required this.approve,
    required this.referenceNumber,
  });

  @override
  State<_ReviewNoteDialog> createState() => _ReviewNoteDialogState();
}

class _ReviewNoteDialogState extends State<_ReviewNoteDialog> {
  final _note = TextEditingController();

  @override
  void initState() {
    super.initState();
    _note.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tone = widget.approve ? DialogTone.success : DialogTone.danger;
    final trimmed = _note.text.trim();

    return AppDialogShell(
      title: widget.approve ? 'Approve this dispute?' : 'Reject this dispute?',
      size: AppDialogSize.compact,
      icon: tone.icon,
      iconColor: tone.color,
      onClose: () => Navigator.of(context).pop(),
      actions: [
        DialogButton.quiet(
          label: 'Cancel',
          onPressed: () => Navigator.of(context).pop(),
        ),
        DialogButton(
          label: widget.approve ? 'Approve' : 'Reject',
          tone: tone,
          onPressed:
              trimmed.isEmpty ? null : () => Navigator.of(context).pop(trimmed),
        ),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _Message(
            widget.approve
                ? 'Report ${widget.referenceNumber}: the prank flag is removed '
                    'and the reporter\'s strike is taken back. The sender\'s '
                    'pending reports return to Live Incidents and Reports.'
                : 'Report ${widget.referenceNumber}: the prank flag stays and '
                    'the reporter is told the dispute was rejected.',
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _note,
            autofocus: true,
            maxLength: 500,
            maxLines: 4,
            minLines: 3,
            decoration: const InputDecoration(
              labelText: 'Review note (required)',
              hintText: 'Explain your decision. The reporter can read it.',
              border: OutlineInputBorder(),
            ),
          ),
        ],
      ),
    );
  }
}
