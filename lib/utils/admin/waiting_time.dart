/// How urgent a pending account is, from how long it has been waiting.
enum WaitingLevel {
  /// Under 24 hours.
  normal,

  /// 24 to 48 hours.
  warning,

  /// Over 48 hours: the review is overdue.
  critical,
}

/// The waiting-time rules for the verification queue. The same 24 h / 48 h
/// thresholds drive the scheduled digest (functions/verification_digest.js).
abstract final class WaitingTime {
  static const warningAfter = Duration(hours: 24);
  static const criticalAfter = Duration(hours: 48);

  static WaitingLevel levelOf(Duration waited) {
    if (waited > criticalAfter) return WaitingLevel.critical;
    if (waited >= warningAfter) return WaitingLevel.warning;

    return WaitingLevel.normal;
  }

  /// "Waiting <1h", "Waiting 18h" (up to two days), then "Waiting 3d".
  static String label(Duration waited) {
    // A device clock a little behind the server's must not show "-2h".
    final d = waited.isNegative ? Duration.zero : waited;

    if (d.inHours < 1) return 'Waiting <1h';
    // Up to and including 48 h it reads in hours, matching where the colour
    // turns red (strictly over 48 h).
    if (d <= criticalAfter) return 'Waiting ${d.inHours}h';

    return 'Waiting ${d.inDays}d';
  }
}
