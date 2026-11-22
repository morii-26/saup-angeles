import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '/models/admin/prank_dispute_model.dart';
import '/providers/admin/prank_dispute_provider.dart';
import '/utils/app_colors.dart';

/// Pending prank disputes from the mobile app, for a Super Admin to approve or
/// reject. Renders nothing while there are none. Approving un-flags the report
/// (done by the onPrankDisputeResolved Cloud Function, not here).
class PrankDisputesPanel extends ConsumerWidget {
  const PrankDisputesPanel({super.key});

  Future<void> _decide(
    BuildContext context,
    WidgetRef ref,
    PrankDispute dispute, {
    required bool approve,
  }) async {
    final noteController = TextEditingController();

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(approve ? 'Approve this dispute?' : 'Reject this dispute?'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              approve
                  ? 'The prank flag on this report is removed and the '
                      'reporter\'s strike is taken back.'
                  : 'The prank flag stays. The reporter is told the dispute '
                      'was rejected.',
            ),
            const SizedBox(height: 12),
            TextField(
              controller: noteController,
              maxLength: 500,
              maxLines: 3,
              decoration: const InputDecoration(
                labelText: 'Note to the reporter (optional)',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(approve ? 'Approve' : 'Reject'),
          ),
        ],
      ),
    );

    final note = noteController.text;
    noteController.dispose();

    if (ok != true || !context.mounted) return;

    try {
      await ref
          .read(prankDisputeRepositoryProvider)
          .decide(dispute.reportID, approve: approve, note: note);
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not save the decision: $e')),
      );
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pending = ref.watch(prankDisputesProvider).maybeWhen(
          data: (all) => all.where((d) => d.isPending).toList(),
          orElse: () => const <PrankDispute>[],
        );

    if (pending.isEmpty) return const SizedBox.shrink();

    final format = DateFormat('MMM d, y h:mm a');

    return Padding(
      padding: const EdgeInsets.only(bottom: 20),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: AppColors.border),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Prank disputes awaiting review (${pending.length})',
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 12),
            for (final d in pending)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            d.referenceNumber.isEmpty
                                ? d.reportID
                                : 'Report ${d.referenceNumber}',
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                          if (d.createdAt != null)
                            Text(
                              format.format(d.createdAt!),
                              style: const TextStyle(
                                fontSize: 12,
                                color: AppColors.text2,
                              ),
                            ),
                          const SizedBox(height: 4),
                          SelectableText(d.reason),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    OutlinedButton(
                      onPressed: () => _decide(context, ref, d, approve: false),
                      child: const Text('Reject'),
                    ),
                    const SizedBox(width: 8),
                    FilledButton(
                      onPressed: () => _decide(context, ref, d, approve: true),
                      child: const Text('Approve'),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}
