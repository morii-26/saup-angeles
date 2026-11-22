import 'package:cloud_firestore/cloud_firestore.dart';

/// A reporter's dispute of a prank flag: `prank_disputes/{reportID}`.
///
/// Created by the mobile `disputePrankReport` callable (never by the web app).
/// A Super Admin decides it by updating [status], [reviewedBy], [reviewedAt]
/// and [reviewNote]; the mobile `onPrankDisputeResolved` Cloud Function then
/// un-flags the report (approved), fixes the strike count, writes the audit
/// entry and notifies the reporter.
class PrankDispute {
  static const pending = 'pending';
  static const approved = 'approved';
  static const rejected = 'rejected';

  final String reportID;
  final String userID;
  final String referenceNumber;
  final String reason;

  /// 'pending' | 'approved' | 'rejected'.
  final String status;
  final DateTime? createdAt;
  final DateTime? reviewedAt;
  final String? reviewedBy;
  final String? reviewNote;

  const PrankDispute({
    required this.reportID,
    required this.userID,
    this.referenceNumber = '',
    this.reason = '',
    this.status = pending,
    this.createdAt,
    this.reviewedAt,
    this.reviewedBy,
    this.reviewNote,
  });

  bool get isPending => status == pending;

  factory PrankDispute.fromMap(Map<String, dynamic> map, String id) {
    String? text(Object? v) {
      final s = (v as String?)?.trim();
      return s == null || s.isEmpty ? null : s;
    }

    return PrankDispute(
      reportID: text(map['reportID']) ?? id,
      userID: map['userID'] as String? ?? '',
      referenceNumber: map['referenceNumber'] as String? ?? '',
      reason: map['reason'] as String? ?? '',
      status: map['status'] as String? ?? pending,
      createdAt: (map['createdAt'] as Timestamp?)?.toDate(),
      reviewedAt: (map['reviewedAt'] as Timestamp?)?.toDate(),
      reviewedBy: text(map['reviewedBy']),
      reviewNote: text(map['reviewNote']),
    );
  }
}
