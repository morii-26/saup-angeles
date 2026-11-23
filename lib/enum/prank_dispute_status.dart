/// State of a prank dispute (`prank_disputes/{reportID}.status`).
enum PrankDisputeStatusEnum { pending, approved, rejected }

extension PrankDisputeStatusEnumX on PrankDisputeStatusEnum {
  /// The value stored in Firestore.
  String get value => name;

  String get label => switch (this) {
        PrankDisputeStatusEnum.pending => 'Pending review',
        PrankDisputeStatusEnum.approved => 'Approved',
        PrankDisputeStatusEnum.rejected => 'Rejected',
      };

  bool get isDecided => this != PrankDisputeStatusEnum.pending;
}

/// Reads a stored status. Unknown or missing values count as pending, so a
/// malformed document can never look like a decided one.
PrankDisputeStatusEnum parsePrankDisputeStatus(String? value) {
  for (final status in PrankDisputeStatusEnum.values) {
    if (status.name == value) return status;
  }
  return PrankDisputeStatusEnum.pending;
}
