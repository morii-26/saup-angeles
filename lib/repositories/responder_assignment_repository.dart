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

/// A vehicle-mate who was NOT sent with the primary, and why.
class CoDispatchSkip {
  final String responderId;
  final String name;
  final String reason;

  const CoDispatchSkip({
    required this.responderId,
    required this.name,
    required this.reason,
  });
}

/// What a dispatch did beyond the primary responder.
class DispatchOutcome {
  /// The vehicle the primary crews and the response now records ('' = none).
  final String vehicleName;

  /// Crew members sent along with the primary.
  final List<String> coResponderNames;

  /// Crew members who could not be sent (off duty, on another incident...).
  final List<CoDispatchSkip> skipped;

  const DispatchOutcome({
    this.vehicleName = '',
    this.coResponderNames = const [],
    this.skipped = const [],
  });

  static const none = DispatchOutcome();

  bool get hasCoDispatch => coResponderNames.isNotEmpty;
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
  /// VEHICLE CO-DISPATCH: when the responder crews a vehicle, every OTHER
  /// member of that crew who is free is dispatched with them in the same
  /// transaction: locked (isAvailable: false, currentReportID) and written on
  /// the response (assignedVehicle*, coResponderIDs, coResponders). A crew
  /// member who cannot be sent (inactive, off duty, on another incident) is
  /// skipped, not an error, and listed in the returned [DispatchOutcome]. On
  /// a reassign, the previous crew is freed. Crew members are freed when the
  /// response ends by the releaseCoRespondersOnResponseEnd Cloud Function.
  ///
  /// There is no release counterpart for the primary here: responders free
  /// themselves from the mobile app when they clear an incident.
  ///
  /// REASSIGN TO ANOTHER REPORT: pass [fromReportId] to move a responder who
  /// is already working another of this station's reports (accepted or en
  /// route) onto [reportId], with no manual un-dispatch first. In the SAME
  /// transaction the response on [fromReportId] drops the responder (and
  /// their partner and vehicle crew, who travel with them) and goes back to
  /// `pending`, while the responder stays locked (isAvailable: false) with
  /// `currentReportID` pointing at [reportId]. Refused when the responder is
  /// not the assignee of [fromReportId], or that report is already on scene
  /// or resolved.
  Future<DispatchOutcome> dispatchResponder({
    required String reportId,
    required String responderId,
    String? partnerId,
    String? dispatchNote,
    String? fromReportId,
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
