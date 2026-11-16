import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/providers/ingest_sms_report_provider.dart';
import '/utils/app_colors.dart';
import '/widgets/reports/ingest_sms_report_dialog.dart';
import '/widgets/common/dialog_kit.dart';

/// Floating chip, bottom-right of the dispatcher dashboard, shown while a
/// "Log SMS Report" form is minimized. It stays on screen across tabs, so
/// the dispatcher can look something up elsewhere and come back.
///
/// Place it as a direct child of a Stack (it returns a Positioned).
class SmsDraftDock extends ConsumerWidget {
  const SmsDraftDock({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final draft = ref.watch(ingestSmsReportProvider);

    if (!draft.minimized) return const SizedBox.shrink();

    final answered = draft.guidance.where((g) => g.answer != null).length;
    final progress = [
      if (draft.reporterQuery.trim().isNotEmpty) 'reporter',
      if (draft.contactNumber.trim().isNotEmpty) 'contact',
      if (draft.location != null) 'location',
      if (draft.guidance.isNotEmpty)
        '$answered/${draft.guidance.length} answers',
    ];

    return Positioned(
      right: 20,
      bottom: 20,
      child: Material(
        color: Colors.white,
        elevation: 6,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          constraints: const BoxConstraints(maxWidth: 340),
          padding: const EdgeInsets.fromLTRB(14, 10, 6, 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: AppColors.brand.withAlpha(90)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.sms_outlined, color: AppColors.brand),
              const SizedBox(width: 10),
              Flexible(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'SMS report in progress',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: AppColors.text1,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      progress.isEmpty
                          ? draft.referenceNumber
                          : '${draft.referenceNumber}  -  ${progress.join(', ')}',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 11.5,
                        color: AppColors.text2,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              FilledButton(
                onPressed: () => showLogSmsReportDialog(context, ref),
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.brand,
                  visualDensity: VisualDensity.compact,
                ),
                child: const Text('Resume'),
              ),
              IconButton(
                tooltip: 'Discard this draft',
                visualDensity: VisualDensity.compact,
                iconSize: 18,
                icon: const Icon(Icons.close),
                onPressed: () => _confirmDiscard(context, ref),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _confirmDiscard(BuildContext context, WidgetRef ref) async {
    final discard = await showConfirmDialog(
      context,
      title: 'Throw away this draft?',
      message: 'The SMS report you were filling in will be deleted.',
      confirmLabel: 'Yes, Discard Draft',
      cancelLabel: 'No, Keep Draft',
      tone: DialogTone.danger,
    );

    if (discard) {
      ref.read(ingestSmsReportProvider.notifier).discard();
    }
  }
}