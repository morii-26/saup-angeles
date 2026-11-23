/// What the setReportPrankFlag Cloud Function did to the reporter's account.
enum PrankFlagOutcome {
  /// Flagged, but the report has no registered reporter (e.g. a guest SMS
  /// report), so there was nobody to give a strike to.
  none,

  /// No longer produced: the 1st prank now suspends reporting (3 days). Kept
  /// so an older deployed function's answer still parses.
  warned,

  /// 1st prank (3 days), 2nd prank (14 days) or 3rd prank (30 days): online
  /// reporting is suspended until [PrankFlagResult.suspendedUntil].
  suspended,

  /// 4th (or later) prank: online reporting is banned.
  banned,

  /// A flag was removed and the reporter is no longer suspended or banned.
  restored,

  /// A flag was removed; the account's state did not need to change.
  unflagged,

  /// The report was already in the requested state (e.g. a double click).
  unchanged;

  static PrankFlagOutcome parse(String? value) {
    for (final outcome in values) {
      if (outcome.name == value) return outcome;
    }
    return PrankFlagOutcome.none;
  }
}

class PrankFlagResult {
  final String reportId;

  /// The report's prank flag after the call.
  final bool isPrank;

  /// The reporter's prank reports after the call, including this one when it
  /// is flagged.
  final int strikeCount;

  final PrankFlagOutcome outcome;

  /// Whether the reporter's online reporting is suspended or banned after
  /// the call.
  final bool reportingRestricted;

  /// Whether reporting is permanently banned (4+ pranks) after the call.
  final bool reportingBanned;

  /// When a suspension ends, or null when there is none.
  final DateTime? suspendedUntil;

  /// False when the Firestore changes committed but the reporter's sessions
  /// could not be ended / repaired in Firebase Auth. Rare; logged server-side.
  final bool authSynced;

  const PrankFlagResult({
    required this.reportId,
    required this.isPrank,
    required this.strikeCount,
    required this.outcome,
    required this.reportingRestricted,
    this.reportingBanned = false,
    this.suspendedUntil,
    required this.authSynced,
  });

  factory PrankFlagResult.fromMap(Map<String, dynamic> map) {
    return PrankFlagResult(
      reportId: map['reportId'] as String? ?? '',
      isPrank: map['isPrank'] == true,
      strikeCount: (map['strikeCount'] as num?)?.toInt() ?? 0,
      outcome: PrankFlagOutcome.parse(map['outcome'] as String?),
      reportingRestricted: map['reportingRestricted'] == true,
      reportingBanned: map['reportingBanned'] == true,
      suspendedUntil: map['suspendedUntil'] is num
          ? DateTime.fromMillisecondsSinceEpoch(
              (map['suspendedUntil'] as num).toInt())
          : null,
      authSynced: map['authSynced'] != false,
    );
  }
}
