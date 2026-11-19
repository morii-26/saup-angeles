import '/models/active_assignment.dart';
import '/models/responder_model.dart';

/// Thrown when the chosen responder is no longer available (e.g. another
/// dispatcher sent them somewhere a moment ago).
class ResponderUnavailableException implements Exception {
  final String message;

  const ResponderUnavailableException([
    this.message = 'That responder is no longer available.',
  ]);

  @override
  String toString() => 'ResponderUnavailableException: $message';
}

/// Thrown when the chosen partner officer (police buddy system) can't be
/// paired any more: they were paired elsewhere a moment ago, deactivated, or
/// belong to another station.
class PartnerUnavailableException implements Exception {
  final String message;

  const PartnerUnavailableException([
    this.message = 'That partner officer is no longer available.',
  ]);

  @override
  String toString() => 'PartnerUnavailableException: $message';
}

/// Thrown when the chosen team can't be assigned any more: it was deleted,
/// lost its leader, or its leader is busy, off duty or inactive.
class TeamUnavailableException implements Exception {
  final String message;

  const TeamUnavailableException([
    this.message = 'That team is no longer available.',
  ]);

  @override
  String toString() => 'TeamUnavailableException: $message';
}

/// Thrown when the report already has a responder, or is already
/// on scene / resolved, so it can't be dispatched again.
class ReportAlreadyDispatchedException implements Exception {
  final String message;

  const ReportAlreadyDispatchedException([
    this.message = 'This report already has a responder assigned.',
  ]);

  @override
  String toString() => 'ReportAlreadyDispatchedException: $message';
}

/// Thrown when a dispatcher note cannot be added: it is blank, the response
/// is already resolved, or the response belongs to another station.
class DispatchNoteException implements Exception {
  final String message;

  const DispatchNoteException(this.message);

  @override
  String toString() => 'DispatchNoteException: $message';
}

abstract class ResponderAssignmentRepository {
  /// Live list of responders that are free to be dispatched — same
  /// department and, when the dispatcher has an agency, same agency. Busy
  /// responders never appear here, and drop out of the stream the moment
  /// they are dispatched.
  Stream<List<ResponderModel>> watchAvailableResponders();

  /// Live list of partner officers (police buddy system) that are free to be
  /// paired: same station as the dispatcher, active, not already paired on
  /// another incident. Empty for non-police dispatchers. Partners never
  /// appear in [watchAvailableResponders] or [watchActiveResponders].
  Stream<List<ResponderModel>> watchAvailablePartners();

  /// Live list of ALL active responders in the dispatcher's department,
  /// busy and free alike (each carries [ResponderModel.isAvailable]).
  /// Used for dashboard counts; dispatching only ever lists the available
  /// ones via [watchAvailableResponders].
  Stream<List<ResponderModel>> watchActiveResponders();

  /// Atomically assigns [responderId] to THIS STATION'S response on
  /// [reportId] (`responses/{reportId}_{department}`): locks the responder
  /// (isAvailable: false) and sets the response to `accepted` with the
  /// assignee and acceptedAt, or changes nothing. The report is never written;
  /// its status is derived by a Cloud Function.
  ///
  /// Also used to REASSIGN while the response is still pending/accepted: the
  /// previous responder is freed in the same transaction (and the
  /// onResponseWritten function removes their map pin).
  ///
  /// [partnerId] optionally pairs a partner officer (police only) with the
  /// responder: the partner is locked in the same transaction and their id
  /// and name are written on the response next to the primary's. A partner
  /// from a previous assignment is freed on a reassign. Null/empty = solo.
  ///
  /// [dispatchNote] is the dispatcher's optional "Dispatch Notes /
  /// Instructions" for the responder. When it has text (after trimming) it is
  /// appended to `dispatchNotes` on the same response in the SAME transaction,
  /// so the note and the assignment are saved together or not at all. Blank =
  /// nothing is written. A reassignment appends another entry; earlier ones
  /// are kept.
  ///
  /// Throws [ResponderUnavailableException], [PartnerUnavailableException]
  /// or [ReportAlreadyDispatchedException] when the state changed underneath
  /// the caller. Other errors propagate unwrapped.
  ///
  /// There is no release counterpart for the primary here: responders free
  /// themselves from the mobile app when they clear an incident.
  ///
  /// REASSIGN TO ANOTHER REPORT: pass [fromReportId] to move a responder who
  /// is already working another of this station's reports (accepted or en
  /// route) onto [reportId], with no manual un-dispatch first. In the SAME
  /// transaction the response on [fromReportId] is put ON HOLD (`held`, with
  /// the stage it was in saved as `statusBeforeHold`) and keeps its
  /// responder, who can be taken back with a Resume. Their partner travels
  /// with them. The responder stays locked (isAvailable: false) with
  /// `currentReportID` pointing at [reportId]. Refused when the responder is
  /// not the assignee of [fromReportId], or that report is already on scene
  /// or resolved.
  Future<void> dispatchResponder({
    required String reportId,
    required String responderId,
    String? partnerId,
    String? dispatchNote,
    String? fromReportId,
  });

  /// Atomically assigns the whole team [teamId] to THIS STATION'S response on
  /// [reportId], in ONE update of `responses/{reportID}_{serviceType}`:
  /// `assignedTo` = the team's leader (they own the case, share location and
  /// control the sub leader switches) and `teamID` = the team, together with
  /// the usual `accepted` status, leader name and optional [dispatchNote].
  ///
  /// The dashboard writes none of `participantIDs`, `subLeaderID`,
  /// `subLeaderCanUpdate` or `subLeaderCanViewMedical`, and no member's
  /// `isAvailable`: the `onResponseAssigned` Cloud Function sets all of them a
  /// moment later (and resets both delegation switches to off on every new
  /// assignment). The team shows up on the mobile side once it has run.
  ///
  /// Only the leader's availability is checked here (a team can only be
  /// assigned through its leader). A team that is already on this report, or
  /// a report that is already dispatched, on scene or resolved, is refused.
  ///
  /// Throws [TeamUnavailableException] or [ReportAlreadyDispatchedException]
  /// when the state changed underneath the caller. Other errors propagate
  /// unwrapped.
  Future<void> dispatchTeam({
    required String reportId,
    required String teamId,
    String? dispatchNote,
  });

  /// Live list of this station's responders that can be moved to another
  /// report: the primary of every response that is accepted or en route.
  /// Empty for a dispatcher with no station.
  Stream<List<ActiveAssignment>> watchReassignableAssignments();

  /// Appends one dispatcher note to `responses/{reportId}_{serviceType}` for
  /// the signed-in dispatcher's own station, at ANY point while the response
  /// is open (pending, accepted, dispatched or on scene), with or without a
  /// responder assigned. Independent of [dispatchResponder].
  ///
  /// The entry carries the dispatcher's uid and name (`authorID`,
  /// `authorName`), a client timestamp, and the current assignee
  /// (`responderID`, `responderName`) when there is one. It is added in a
  /// transaction against the latest response, so two notes written at the
  /// same moment are both kept. The response stream the report dialog (and
  /// the responder app) already listens to delivers it at once.
  ///
  /// Throws [DispatchNoteException] when [text] is blank, the response is
  /// resolved, or it is not this station's. Other errors propagate unwrapped.
  Future<void> addDispatchNote({
    required String reportId,
    required String text,
  });
}
