import 'package:flutter/material.dart';

import '/utils/app_colors.dart';

/// The icon / big number / label card shown above the Reports tables.
/// Same look as the cards on the dispatcher Reports tab.
class ReportSummaryCard extends StatelessWidget {
  final String title;
  final String value;
  final IconData icon;

  const ReportSummaryCard({
    super.key,
    required this.title,
    required this.value,
    required this.icon,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: AppColors.brand),
          const SizedBox(height: 12),
          Text(
            value,
            style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 4),
          Text(title, style: const TextStyle(color: AppColors.text2)),
        ],
      ),
    );
  }
}
