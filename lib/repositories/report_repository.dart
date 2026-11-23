import '/enum/emergency_type.dart';
import '/enum/fire_type.dart';
import '/models/forward_report_result.dart';
import '/models/prank_flag_result.dart';
import '/models/report_model.dart';
import '/enum/report_priority.dart';

abstract class ReportRepository {
  /// The station's queue. Reads `responses` where serviceID == the
  /// dispatcher's station (the query MUST carry that filter or firestore.rules
  /// reject it), then joins `reports/{reportID}` for the incident. Each
  /// report comes back "as seen by" the station (ReportModel.asSeenBy):
  /// status, assignee and timestamps are the station's own response.
  Future<List<ReportModel>> getReports();

  /// Live version of [getReports]. Reports whose incident document is gone
  /// are skipped; the stream waits until every response's report has loaded
  /// once, so the table never flashes a partial list.
  Stream<List<ReportModel>> watchReports();

  /// One report by ID, as seen by this station when it has a response on it
  /// (otherwise the raw report). Reading by ID works for any station that
  /// has a response on the report.
  Future<ReportModel?> getReportById(String reportId);

  Future<void> updateReport(ReportModel report);

  /// Atomically moves THIS STATION'S response to the report from `pending`
  /// to `accepted` (the report itself is never written; its status is derived).
  ///
  /// Returns `true` if this call accepted it, or `false` if the response was
  /// no longer pending (e.g. another dispatcher got there first).
  /// Errors propagate to the caller.
  Future<bool> acceptReport(String reportId);

  /// Closes THIS STATION'S response without dispatching anyone: status
  /// `resolved` plus `resolvedAt`. This is how an unneeded service (typically
  /// a secondary one) is dismissed; without it the report could never resolve,
  /// because its status is derived from every response. A responder already
  /// assigned (but not yet en route) is released in the same transaction.
  ///
  /// Returns `true` if closed, `false` if the response had already moved on
  /// (dispatched, on scene or resolved). Errors propagate to the caller.
  Future<bool> closeResponseWithoutDispatch(String reportId);

  /// Reopens THIS STATION'S resolved response: back to `pending`, with the
  /// assignee, timestamps and ETA cleared so the incident can be dispatched
  /// afresh. The Cloud Function then clears the report's own `resolvedAt`.
  ///
  /// Returns `true` if reopened, `false` if the response wasn't resolved.
  Future<bool> reopenResponse(String reportId);

  /// Puts THIS STATION'S response on hold (`held`), e.g. because its
  /// responder is needed on a higher-priority report. Only an `accepted` or
  /// `dispatched` response can be held. The stage it was in is saved as
  /// `statusBeforeHold` and the time as `heldAt`. The assignee stays on the
  /// response (the mobile app shows it as "On Hold"), but the responder and
  /// their partner are released so they can be sent elsewhere; a team case is
  /// left to the Cloud Functions.
  ///
  /// Returns `true` if held, `false` if the response wasn't accepted or
  /// dispatched any more.
  Future<bool> holdResponse(String reportId);

  /// Resumes THIS STATION'S held response: back to the stage it was in
  /// (`statusBeforeHold`, `accepted` when unknown) and the responder is
  /// locked to it again. Throws [ResponderUnavailableException] while the
  /// responder is still busy on another open report.
  ///
  /// Returns `true` if resumed, `false` if the response wasn't held.
  Future<bool> resumeResponse(String reportId);

  /// [cancel] Confirms the reporter's cancel request on THIS STATION'S
  /// response (`cancelRequestedAt` set by the mobile cancelReport function):
  /// status -> `cancelled`, `cancelledBy: dispatcher`, and a single assigned
  /// responder (and partner) is released. Returns `false` when there was no
  /// open cancel request any more.
  Future<bool> confirmCancelRequest(String reportId);

  /// [cancel] Declines the cancel request: clears `cancelRequestedAt` and the
  /// response carries on unchanged. Returns `false` when there was none.
  Future<bool> declineCancelRequest(String reportId);

  /// Updates just the `priority` field via a partial write, not the whole
  /// document — same reasoning as acceptReport: a full updateReport()
  /// overwrite could clobber a concurrent status/dispatch change that lands
  /// while this call is in flight.
  Future<void> updateReportPriority(String reportId, ReportPriorityEnum priority);

  /// Corrects the fire type of a fire report (a dispatcher fixing a misreported
  /// type) with a partial write of just the `fireType` field, for the same
  /// reason as [updateReportPriority]. `fireType` lives on the shared incident
  /// (`reports/{id}`), not on a service's `responses` document, so every
  /// station involved sees the correction.
  Future<void> updateReportFireType(String reportId, FireTypeEnum fireType);

  /// Forwards the incident to every station in [targets], through the
  /// `forwardReport` Cloud Function. Each target is a (service, station) pair:
  ///
  ///  * another DEPARTMENT: `responses/{reportId}_{service}` routed to that
  ///    station, and the service is added to the report's
  ///    `secondaryServices` (only the primary service's dispatcher may);
  ///  * another STATION of the dispatcher's own department:
  ///    `responses/{reportId}_{service}_{stationId}` (any station with an open
  ///    response may).
  ///
  /// All responses (plus one audit entry per target) commit in one
  /// transaction: all or nothing, and an existing response is never
  /// overwritten.
  ///
  /// Not a client write on purpose: firestore.rules allow no client create on
  /// `responses`. FirebaseFunctionsException propagates unchanged so the View
  /// can switch on `.code` (already-exists, permission-denied, ...).
  Future<List<ForwardReportResult>> forwardReport({
    required String reportId,
    required List<ForwardTarget> targets,
  });

  /// Creates a new report and returns its document ID.
  ///
  /// `createdAt` is written as a server timestamp, so whatever value the
  /// caller put in [report.createdAt] is ignored. `reportID` is replaced
  /// with the generated document ID.
  Future<String> createReport(ReportModel report);

  /// Whether any report already uses [referenceNumber].
  Future<bool> referenceNumberExists(String referenceNumber);

  /// Waits for `responses/{reportId}_{service}` to exist, which the
  /// onReportCreated Cloud Function writes shortly after a report is created.
  /// Returns true once it appears, false if [timeout] passes first (the
  /// report is saved but may not reach the station's queue), and null when
  /// it cannot be checked at all (a permission or network error).
  Future<bool?> waitForResponse(
    String reportId,
    EmergencyType service, {
    Duration timeout = const Duration(seconds: 8),
  });

  /// Flags ([isPrank] true) or un-flags a report as a prank through the
  /// `setReportPrankFlag` Cloud Function, which also applies the reporter's
  /// strike (3-day suspension on the first, 14 days on the second, 30 on the
  /// third, a ban on the fourth) or restores
  /// them when a flag is removed. [reason] is kept in the audit log.
  ///
  /// Not a plain Firestore write on purpose: dispatchers can't write `users`,
  /// and revoking a login needs the Admin SDK. FirebaseFunctionsException
  /// propagates unchanged so the View can switch on `.code`.
  Future<PrankFlagResult> setReportPrankFlag(
    String reportId, {
    required bool isPrank,
    String? reason,
  });
}