import 'package:flutter/material.dart';

import '/models/admin/admin_notification.dart';

/// How one Super Admin notification looks: the bold line above its message
/// (the title), plus the accent colour and icon. The bell rows and the
/// top banner both use this so they always agree.
class AdminNotificationStyle {
  const AdminNotificationStyle({
    required this.title,
    required this.color,
    required this.icon,
  });

  final String title;
  final Color color;
  final IconData icon;
}

AdminNotificationStyle adminNotificationStyleFor(AdminNotification n) {
  return switch (n.alertType) {
    VerificationAlertType.newAccount => const AdminNotificationStyle(
        title: 'New account to verify',
        color: Color(0xFF1565C0),
        icon: Icons.person_add_alt_1_outlined,
      ),
    VerificationAlertType.resubmission => const AdminNotificationStyle(
        title: 'Documents resubmitted',
        color: Color(0xFF1565C0),
        icon: Icons.refresh,
      ),
    VerificationAlertType.staleDigest => AdminNotificationStyle(
        title: n.isCritical
            ? 'Verifications overdue'
            : 'Verifications waiting',
        color: n.isCritical ? const Color(0xFFB71C1C) : const Color(0xFFE65100),
        icon: Icons.schedule,
      ),
    VerificationAlertType.unverifiedThreeDays => const AdminNotificationStyle(
        title: 'Unverified for 3+ days',
        color: Color(0xFFB71C1C),
        icon: Icons.hourglass_bottom,
      ),
    VerificationAlertType.profileEdit => const AdminNotificationStyle(
        title: 'Profile updated',
        color: Color(0xFF00695C),
        icon: Icons.manage_accounts_outlined,
      ),
  };
}
