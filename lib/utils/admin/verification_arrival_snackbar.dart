import 'package:flutter/material.dart';

import '/models/admin/admin_notification.dart';

/// The real-time banner: a floating bar that says who just arrived in the
/// verification queue (or, for the scheduled digest, how many accounts have
/// been waiting too long), with a "Review" button that opens the queue.
/// Blue for an arrival, orange for a digest, red when some accounts are
/// overdue (over 48 hours).
void showVerificationArrival(
  BuildContext context,
  AdminNotification notification, {
  required VoidCallback onReview,
}) {
  final (Color color, IconData icon) = switch (notification.alertType) {
    VerificationAlertType.newAccount => (
        const Color(0xFF1565C0),
        Icons.person_add_alt_1_outlined,
      ),
    VerificationAlertType.resubmission => (
        const Color(0xFF1565C0),
        Icons.refresh,
      ),
    VerificationAlertType.staleDigest => (
        notification.isCritical
            ? const Color(0xFFB71C1C)
            : const Color(0xFFE65100),
        Icons.schedule,
      ),
    VerificationAlertType.unverifiedThreeDays => (
        const Color(0xFFB71C1C),
        Icons.hourglass_bottom,
      ),
    VerificationAlertType.profileEdit => (
        const Color(0xFF00695C),
        Icons.manage_accounts_outlined,
      ),
  };

  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        backgroundColor: color,
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 10),
        showCloseIcon: true,
        closeIconColor: Colors.white,
        content: Row(
          children: [
            Icon(icon, size: 18, color: Colors.white),
            const SizedBox(width: 10),
            Expanded(child: Text(notification.message)),
          ],
        ),
        action: SnackBarAction(
          label: 'Review',
          textColor: Colors.white,
          onPressed: onReview,
        ),
      ),
    );
}
