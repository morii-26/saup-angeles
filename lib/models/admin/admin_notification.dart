import 'package:cloud_firestore/cloud_firestore.dart';
import '/utils/epoch_millis.dart';

/// Why an account arrived in the verification queue. The `code` strings are
/// written by the notifyVerificationArrival Cloud Function
/// (functions/verification_notifications.js); keep the two in sync.
enum VerificationAlertType {
  /// The citizen finished setting up their profile (`isSetup` became true).
  newAccount('new_account'),

  /// A rejected citizen re-uploaded and is pending review again.
  resubmission('resubmission'),

  /// Scheduled reminder: several accounts have waited over 24 hours
  /// (functions/verification_digest.js).
  staleDigest('stale_digest'),

  /// Scheduled, one per account: it has been unverified for 3 days or more
  /// (functions/unverified_account_alerts.js).
  unverifiedThreeDays('unverified_3_days'),

  /// A citizen who had finished setting up edited their profile
  /// (functions/verification_notifications.js, notifyProfileEdited).
  profileEdit('profile_edit');

  const VerificationAlertType(this.code);

  final String code;

  /// Null for a value this build doesn't know (e.g. added by a newer
  /// function), so an unknown alert is skipped instead of breaking the stream.
  static VerificationAlertType? tryParse(Object? raw) {
    for (final type in values) {
      if (type.code == raw) return type;
    }

    return null;
  }
}

/// One document of `admin_notifications`, written by a Cloud Function and
/// read by Super Admins.
class AdminNotification {
  final String id;
  final VerificationAlertType alertType;

  /// The citizen the alert is about (`users/{userId}`).
  final String userId;
  final String userName;

  /// A ready-to-show sentence, e.g. "Maria Cruz resubmitted their documents
  /// for verification."
  final String message;

  final DateTime? createdAt;

  /// Digest only: accounts waiting over 24 hours, and the part of those
  /// waiting over 48 hours (overdue). Zero for other alerts.
  final int staleCount;
  final int criticalCount;

  /// Unverified-account alert only: how many days the account had been
  /// unverified when the alert was written. Zero for other alerts.
  final int daysUnverified;

  /// Profile-edit alert only: which kinds of details changed ("name",
  /// "contact number", ...). Never the values. Empty for other alerts.
  final List<String> changedFields;

  const AdminNotification({
    required this.id,
    required this.alertType,
    required this.userId,
    required this.userName,
    required this.message,
    required this.createdAt,
    this.staleCount = 0,
    this.criticalCount = 0,
    this.daysUnverified = 0,
    this.changedFields = const [],
  });

  /// A digest that includes accounts waiting over 48 hours.
  bool get isCritical =>
      alertType == VerificationAlertType.staleDigest && criticalCount > 0;

  /// Null for a malformed document or an alert type this build doesn't know.
  static AdminNotification? fromMap(Map<String, dynamic>? map, String id) {
    if (map == null) return null;

    final alertType = VerificationAlertType.tryParse(map['alertType']);
    if (alertType == null) return null;

    String text(String key) {
      final v = map[key];
      return v is String ? v.trim() : '';
    }

    final userName = text('userName').isEmpty ? 'A citizen' : text('userName');
    final createdAt = map['createdAt'];

    int count(String key) {
      final v = map[key];
      return v is num ? v.toInt() : 0;
    }

    return AdminNotification(
      id: id,
      alertType: alertType,
      userId: text('userId'),
      userName: userName,
      message: text('message').isEmpty
          ? switch (alertType) {
              VerificationAlertType.newAccount =>
                '$userName is waiting for verification.',
              VerificationAlertType.resubmission =>
                '$userName resubmitted their documents for verification.',
              VerificationAlertType.staleDigest =>
                '${count('staleCount')} accounts have been waiting more '
                    'than 24 hours for verification.',
              VerificationAlertType.unverifiedThreeDays =>
                'Account $userName has been unverified for '
                    '${count('daysUnverified') == 0 ? 3 : count('daysUnverified')}'
                    ' days. Action required.',
              VerificationAlertType.profileEdit =>
                '$userName updated their profile.',
            }
          : text('message'),
      createdAt: parseEpochDateTime(
        createdAt,
        secondsBelow: kEpochSecondsCutoff,
      ),
      staleCount: count('staleCount'),
      criticalCount: count('criticalCount'),
      daysUnverified: count('daysUnverified'),
      changedFields: [
        if (map['changedFields'] case final List fields)
          for (final f in fields)
            if (f is String && f.trim().isNotEmpty) f.trim(),
      ],
    );
  }
}
