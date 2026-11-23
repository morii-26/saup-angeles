import 'package:cloud_firestore/cloud_firestore.dart';

import '/enum/prank_dispute_status.dart';

/// A reporter's dispute of a prank flag: `prank_disputes/{reportID}`.
///
/// Created by the mobile `disputePrankReport` callable (never by the web app).
/// A Dispatcher of the station that holds the report, or a Super Admin, decides
/// it by updating [status], [reviewedBy], [reviewedAt] and [reviewNote]; the
/// mobile `onPrankDisputeResolved` Cloud Function then un-flags the report
/// (approved), fixes the strike count, writes the audit entry and notifies the
/// reporter.
class PrankDispute {
  final String reportID;

  /// The flagged reporter. Internal: used for linkage and queries only, never
  /// shown in the UI.
  final String userID;
  final String referenceNumber;
  final String reason;
  final PrankDisputeStatusEnum status;
  final DateTime? createdAt;
  final DateTime? reviewedAt;

  /// Name of the reviewer (Dispatcher full name).
  final String? reviewedBy;
  final String? reviewNote;

  const PrankDispute({
    required this.reportID,
    required this.userID,
    this.referenceNumber = '',
    this.reason = '',
    this.status = PrankDisputeStatusEnum.pending,
    this.createdAt,
    this.reviewedAt,
    this.reviewedBy,
    this.reviewNote,
  });

  bool get isPending => status == PrankDisputeStatusEnum.pending;

  factory PrankDispute.fromMap(Map<String, dynamic> map, String id) {
    String? text(Object? v) {
      final s = v is String ? v.trim() : null;
      return s == null || s.isEmpty ? null : s;
    }

    return PrankDispute(
      reportID: text(map['reportID']) ?? id,
      // `userID` is what the mobile function writes; the others are accepted
      // spellings of the same field.
      userID: text(map['userID']) ??
          text(map['userId']) ??
          text(map['usedID']) ??
          '',
      referenceNumber: map['referenceNumber'] as String? ?? '',
      reason: map['reason'] as String? ?? '',
      status: parsePrankDisputeStatus(map['status'] as String?),
      createdAt: (map['createdAt'] as Timestamp?)?.toDate(),
      reviewedAt: (map['reviewedAt'] as Timestamp?)?.toDate(),
      reviewedBy: text(map['reviewedBy']),
      reviewNote: text(map['reviewNote']),
    );
  }
}
