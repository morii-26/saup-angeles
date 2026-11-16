import 'package:flutter/material.dart';

import '/providers/available_responders_page_provider.dart';
import '/utils/app_colors.dart';

/// "Showing 1–10 of N" with Previous / Next, shared by the dispatch dialog
/// and the view-only Available Responders dialog.
class ResponderPaginationBar extends StatelessWidget {
  final ResponderPage page;
  final VoidCallback onPrevious;
  final VoidCallback onNext;

  const ResponderPaginationBar({
    super.key,
    required this.page,
    required this.onPrevious,
    required this.onNext,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 4),
      child: Row(
        children: [
          Expanded(
            child: Text(
              'Showing ${page.startIndex}–${page.endIndex} of ${page.totalItems}',
              style: const TextStyle(fontSize: 12, color: AppColors.text2),
            ),
          ),
          OutlinedButton.icon(
            onPressed: page.hasPrevious ? onPrevious : null,
            icon: const Icon(Icons.chevron_left, size: 16),
            label: const Text('Previous'),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Text(
              '${page.currentPage + 1} / ${page.totalPages}',
              style: const TextStyle(fontSize: 12, color: AppColors.text2),
            ),
          ),
          OutlinedButton(
            onPressed: page.hasNext ? onNext : null,
            child: const Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('Next'),
                SizedBox(width: 4),
                Icon(Icons.chevron_right, size: 16),
              ],
            ),
          ),
        ],
      ),
    );
  }
}