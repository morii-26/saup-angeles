import '/enum/report_status.dart';
import '/models/report_model.dart';

/// What the Pranks tab shows: the prank-flagged reports, and the other
/// reports their senders still have waiting (`pending`).
class PrankCases {
  /// Reports with `isPrank == true`, most recently flagged first.
  final List<ReportModel> flagged;

  /// Un-flagged `pending` reports from a sender who has a flagged report,
  /// grouped by sender in the same order as [flagged], newest first inside a
  /// sender. Non-pending reports (accepted, dispatched, resolved, ...) are
  /// never listed: they are not part of the prank case.
  final List<ReportModel> relatedPending;

  const PrankCases({
    this.flagged = const [],
    this.relatedPending = const [],
  });

  bool get isEmpty => flagged.isEmpty && relatedPending.isEmpty;
}

/// Splits [reports] into what the Live Incidents / Reports tables show
/// (`visible`) and what is held out of them (`held`, shown in the Pranks tab).
///
/// Held are:
///  * every prank-flagged report, whatever its status, and
///  * the `pending` reports of a sender who has a flagged report, or whose
///    reporting is currently restricted ([restrictedIds]).
///
/// Nothing else is held: a flagged sender's accepted, dispatched, on-scene,
/// resolved or cancelled reports stay where they are. Pure view filtering:
/// nothing is written, so un-flagging (or an approved dispute) brings the
/// reports straight back with their original status. Reports with no app
/// account (`userID == ''`) are only held when they are flagged themselves.
({List<ReportModel> visible, List<ReportModel> held}) partitionPrankHeldReports(
  Iterable<ReportModel> reports,
  Set<String> restrictedIds,
) {
  final list = reports.toList();

  final senders = <String>{
    ...restrictedIds.where((id) => id.isNotEmpty),
    for (final r in list)
      if (r.isPrank && r.hasAppUser) r.userID,
  };

  final visible = <ReportModel>[];
  final held = <ReportModel>[];

  for (final r in list) {
    final isHeld = r.isPrank ||
        (r.status == ReportStatus.pending &&
            r.hasAppUser &&
            senders.contains(r.userID));

    (isHeld ? held : visible).add(r);
  }

  return (visible: visible, held: held);
}

/// Builds the Pranks tab lists from [reports], which must include the reports
/// held out of the dispatcher tables (a suspended or banned sender's reports
/// are held, and those are exactly the ones that matter here).
///
/// Reports with no app account (`userID == ''`: walk-in or unlinked SMS) have
/// no "same user", so a flagged one stands alone and matches nothing.
PrankCases buildPrankCases(Iterable<ReportModel> reports) {
  final flagged = <ReportModel>[
    for (final r in reports)
      if (r.isPrank) r,
  ]..sort((a, b) {
      final byFlag = (b.prankFlaggedAt ?? b.createdAt)
          .compareTo(a.prankFlaggedAt ?? a.createdAt);

      if (byFlag != 0) return byFlag;

      return a.reportID.compareTo(b.reportID);
    });

  // Sender -> position of their first (most recent) flagged report.
  final senderOrder = <String, int>{};

  for (final r in flagged) {
    if (r.hasAppUser) senderOrder.putIfAbsent(r.userID, () => senderOrder.length);
  }

  final related = <ReportModel>[
    for (final r in reports)
      if (!r.isPrank &&
          r.status == ReportStatus.pending &&
          senderOrder.containsKey(r.userID))
        r,
  ]..sort((a, b) {
      final bySender = senderOrder[a.userID]!.compareTo(senderOrder[b.userID]!);

      if (bySender != 0) return bySender;

      final byNewest = b.createdAt.compareTo(a.createdAt);

      if (byNewest != 0) return byNewest;

      return a.reportID.compareTo(b.reportID);
    });

  return PrankCases(flagged: flagged, relatedPending: related);
}
