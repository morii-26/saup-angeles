import 'package:flutter/material.dart';

import '/enum/emergency_type.dart';
import '/models/notification_alert_model.dart';

/// Icon, department color, and headline label for one notification alert.
/// Shared by the overlay banner and the header bell so both render
/// events identically.
class NotificationAlertStyle {
  const NotificationAlertStyle({
    required this.icon,
    required this.color,
    required this.label,
  });

  final IconData icon;
  final Color color;
  final String label;
}

NotificationAlertStyle notificationStyleFor(NotificationAlertModel alert) {
  final color = _departmentColor(alert.emergencyType);
  final department = _departmentLabel(alert.emergencyType);

  switch (alert.type) {
    case NotificationEventType.newReport:
      return NotificationAlertStyle(
        icon: Icons.report_gmailerrorred_rounded,
        color: color,
        label: 'New $department Report',
      );
    case NotificationEventType.dispatched:
      return NotificationAlertStyle(
        icon: Icons.local_shipping_rounded,
        color: color,
        label: '$department Report Dispatched',
      );
    case NotificationEventType.onScene:
      return NotificationAlertStyle(
        icon: Icons.location_on_rounded,
        color: color,
        label: '$department Responder On Scene',
      );
    case NotificationEventType.resolved:
      return NotificationAlertStyle(
        icon: Icons.check_circle_rounded,
        color: color,
        label: '$department Report Resolved',
      );
    case NotificationEventType.cancelled:
      return NotificationAlertStyle(
        icon: Icons.cancel_rounded,
        color: color,
        label: '$department Report Cancelled',
      );
    case NotificationEventType.responderNote:
      return NotificationAlertStyle(
        icon: Icons.sticky_note_2_rounded,
        color: color,
        label: '$department Responder Note',
      );
    case NotificationEventType.responderAttachment:
      return NotificationAlertStyle(
        icon: Icons.attach_file_rounded,
        color: color,
        label: '$department Responder Attachment',
      );
  }
}

Color _departmentColor(EmergencyType type) {
  switch (type) {
    case EmergencyType.police:
      return const Color(0xFF2563EB);
    case EmergencyType.fire:
      return const Color(0xFFDC2626);
    case EmergencyType.medical:
      return const Color.fromARGB(255, 232, 27, 133);
  }
}

String _departmentLabel(EmergencyType type) {
  switch (type) {
    case EmergencyType.police:
      return 'Police';
    case EmergencyType.fire:
      return 'Fire';
    case EmergencyType.medical:
      return 'Medical & Rescue';
  }
}