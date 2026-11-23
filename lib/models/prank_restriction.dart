/// Why one reporter's online reporting is blocked, read from their `users`
/// document. The strike fields are written by the mobile app's trigger (and
/// lifted by a Super Admin); the dashboard only reads them.
class PrankRestriction {
  /// The `users` document ID, the same value reports store in `userID`.
  final String uid;

  /// 4+ pranks: banned until a Super Admin lifts it. Has no end date.
  final bool banned;

  /// End of a 3 / 14 / 30 day suspension (`reportingSuspendedUntil`), or null.
  final DateTime? suspendedUntil;

  /// Locked by the OLD "deactivate at 2 strikes" rule. Has no end date; it is
  /// cleared by a lift or the next un-flag.
  final bool legacyLock;

  const PrankRestriction({
    required this.uid,
    this.banned = false,
    this.suspendedUntil,
    this.legacyLock = false,
  });

  factory PrankRestriction.fromUserMap(String uid, Map<String, dynamic> map) {
    final until = map['reportingSuspendedUntil'];

    return PrankRestriction(
      uid: uid,
      banned: map['reportingBanned'] == true,
      suspendedUntil: until is num && until > 0
          ? DateTime.fromMillisecondsSinceEpoch(until.toInt())
          : null,
      legacyLock: map['isDeactivated'] == true &&
          map['deactivationReason'] == 'prank_reports',
    );
  }

  /// Whether reporting is blocked at [now]. A suspension stops being active
  /// by itself when [suspendedUntil] passes; nothing is written to Firestore
  /// at that moment, so callers re-evaluate with the current time.
  bool isActiveAt(DateTime now) =>
      banned ||
      legacyLock ||
      (suspendedUntil != null && suspendedUntil!.isAfter(now));
}

/// The reporters whose reporting is blocked at [now].
Set<String> activeRestrictedIds(
  Iterable<PrankRestriction> restrictions,
  DateTime now,
) {
  return {
    for (final r in restrictions)
      if (r.uid.isNotEmpty && r.isActiveAt(now)) r.uid,
  };
}

/// The soonest moment a time-limited suspension ends after [now], or null
/// when there is none (bans and legacy locks have no end). The dashboard
/// schedules a re-check for then.
DateTime? nextRestrictionEnd(
  Iterable<PrankRestriction> restrictions,
  DateTime now,
) {
  DateTime? soonest;

  for (final r in restrictions) {
    final until = r.suspendedUntil;

    if (r.banned || r.legacyLock || until == null || !until.isAfter(now)) {
      continue;
    }

    if (soonest == null || until.isBefore(soonest)) soonest = until;
  }

  return soonest;
}

/// Splits [reports] into the ones dispatchers see and the ones held back
/// because their sender is in [restrictedIds]. Pure view filtering: nothing is
/// written to the report or its responses, so a report keeps its original
/// status and comes back untouched when the restriction ends. Reports with no
/// app account (guest / unlinked SMS) are never held. Order is kept.
({List<T> visible, List<T> held}) partitionHeldReports<T>(
  Iterable<T> reports,
  Set<String> restrictedIds, {
  required String Function(T report) userIdOf,
}) {
  final visible = <T>[];
  final held = <T>[];

  for (final report in reports) {
    final sender = userIdOf(report);

    if (restrictedIds.isNotEmpty &&
        sender.isNotEmpty &&
        restrictedIds.contains(sender)) {
      held.add(report);
    } else {
      visible.add(report);
    }
  }

  return (visible: visible, held: held);
}
