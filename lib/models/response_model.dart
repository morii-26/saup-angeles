import 'package:cloud_firestore/cloud_firestore.dart';

import '/enum/emergency_type.dart';
import '/enum/report_status.dart';
import 'dispatch_note.dart';
import 'responder_attachment.dart';
import 'responder_note.dart';

/// One service's response to a report: `responses/{reportID}_{serviceType}`.
///
/// Created ONLY by the onReportCreated Cloud Function, so this model has no
/// toMap(). Dispatchers change a response through targeted partial updates in
/// the repository (assignedTo, status and its timestamps, ETA), because
/// firestore.rules only allow those keys.
///
/// RETENTION: `responderNotes` and `responderAttachments` are kept on the
/// response document for good. Resolving (or reopening) a response never
/// removes, hides or detaches them (only `status` and its timestamps change),
/// and nothing in this model filters them by [status]: the Report Details
/// dialog and the PDF export read them from here for resolved reports too.
///
/// Per-service notes and attachments are kept as raw maps ([notes] and
/// [attachments] parse them). A dispatcher only ever receives their own
/// station's response, so only their own station's notes and attachments are
/// shown (rules restrict them to the owning station).
class ResponseModel {
  final String responseID;
  final String reportID;

  /// The reporter's uid, copied from the report. '' for an SMS report with no
  /// app account, so never assume it points at a `users` doc ([hasAppUser]).
  final String userID;
  final EmergencyType serviceType;
  final bool isPrimary;

  /// Station (emergencyServices doc ID) this response was routed to. '' when
  /// unrouted.
  final String serviceID;
  final double? serviceDistanceMeters;

  /// 'unrouted' when no active station of this type existed. A Super Admin
  /// has to re-route it.
  final String routingStatus;

  /// ResponderModel.id of the assigned responder (the document's `assignedTo`
  /// field), '' when none.
  final String assignedTo;

  /// The assigned responder's name, stored on the response at dispatch
  /// (`assignedResponderName`). '' when none, or on documents that predate it.
  final String assignedResponderName;

  /// Police buddy system: the partner officer paired with the primary
  /// responder (a non-login `responders/{id}` profile) and their display
  /// name ("PO2 Pedro Santos"), stored together at dispatch. '' when none.
  final String assignedPartnerID;
  final String assignedPartnerName;

  /// `teams/{teamID}` when the operator assigned a whole team (then
  /// [assignedTo] is that team's leader). '' for a single responder.
  final String teamID;

  /// Everyone on the case (the leader plus the team), the team's sub leader
  /// and the two delegation switches the team leader controls from the
  /// mobile app. All four are written ONLY by the `onResponseAssigned` Cloud
  /// Function (and the leader's switches); the dashboard never writes them.
  /// Both switches start off on every new assignment.
  final List<String> participantIDs;
  final String subLeaderID;
  final bool subLeaderCanUpdate;
  final bool subLeaderCanViewMedical;

  /// Responders locked to this response by a dispatch made before vehicles
  /// were removed. Nothing creates them any more; the ids are only read so a
  /// reassign can free anyone still locked.
  final List<String> coResponderIDs;
  final ReportStatus status;
  final DateTime? createdAt;
  final DateTime? acceptedAt;
  final DateTime? dispatchedAt;
  final DateTime? arrivedAt;

  /// When the response was put on hold, and the stage it was in then
  /// (`accepted` or `dispatched`). Both are set together while [status] is
  /// `held` and cleared again on resume.
  final DateTime? heldAt;
  final ReportStatus? statusBeforeHold;
  final DateTime? resolvedAt;

  /// [cancel] Set by the mobile cancelReport function when the reporter asks
  /// to cancel after this service already accepted/dispatched. The station
  /// confirms (status -> cancelled) or declines (clears this field).
  final DateTime? cancelRequestedAt;
  final DateTime? cancelledAt;

  /// 'reporter' or 'dispatcher'; '' when not cancelled.
  final String cancelledBy;

  /// ETA recorded when the responder went en route (a frozen snapshot, not
  /// live; the live ETA comes from the RTDB location).
  final int? etaSeconds;
  final double? etaDistanceMeters;

  final List<dynamic> responderNotes;
  final List<dynamic> responderAttachments;

  /// The dispatcher's instructions for the responder, one entry per
  /// dispatch (append-only). Raw maps; [dispatchInstructions] parses them.
  final List<dynamic> dispatchNotes;

  const ResponseModel({
    required this.responseID,
    required this.reportID,
    required this.serviceType,
    this.userID = '',
    this.isPrimary = false,
    this.serviceID = '',
    this.serviceDistanceMeters,
    this.routingStatus = '',
    this.assignedTo = '',
    this.assignedResponderName = '',
    this.assignedPartnerID = '',
    this.assignedPartnerName = '',
    this.coResponderIDs = const [],
    this.teamID = '',
    this.participantIDs = const [],
    this.subLeaderID = '',
    this.subLeaderCanUpdate = false,
    this.subLeaderCanViewMedical = false,
    this.status = ReportStatus.pending,
    this.createdAt,
    this.acceptedAt,
    this.dispatchedAt,
    this.arrivedAt,
    this.heldAt,
    this.statusBeforeHold,
    this.resolvedAt,
    this.cancelRequestedAt,
    this.cancelledAt,
    this.cancelledBy = '',
    this.etaSeconds,
    this.etaDistanceMeters,
    this.responderNotes = const [],
    this.responderAttachments = const [],
    this.dispatchNotes = const [],
  });

  /// `routingStatus` written when a Super Admin re-routes an unrouted
  /// response by hand. (Only 'unrouted' is defined by the server; this value
  /// just has to differ from it.)
  static const routedStatus = 'routed';

  /// Firestore field holding the assigned responder's id.
  static const responderIdField = 'assignedTo';

  /// Firestore field holding the assigned responder's name.
  static const responderNameField = 'assignedResponderName';

  /// Firestore field holding the dispatcher's instructions (append-only).
  static const dispatchNotesField = 'dispatchNotes';

  /// Firestore fields holding the paired partner officer's id and name.
  static const partnerIdField = 'assignedPartnerID';
  static const partnerNameField = 'assignedPartnerName';

  /// Firestore field holding the assigned team's id (null/absent = a single
  /// responder or nobody).
  static const teamIdField = 'teamID';

  /// Leftover crew fields from old dispatches (cleared on every dispatch).
  static const coResponderIdsField = 'coResponderIDs';
  static const coRespondersField = 'coResponders';

  /// The leftover crew ids of a raw response document.
  static List<String> coResponderIdsOf(Map<String, dynamic> data) {
    final raw = data[coResponderIdsField];

    return raw is List ? raw.whereType<String>().toList() : const <String>[];
  }

  /// The partner id of a raw response document ('' when none).
  static String partnerOf(Map<String, dynamic> data) =>
      (data[partnerIdField] as String?)?.trim() ?? '';

  /// The responder id of a raw response document ('' when nobody is assigned).
  static String assigneeOf(Map<String, dynamic> data) =>
      (data[responderIdField] as String?)?.trim() ?? '';

  /// The assigned team's id of a raw response document ('' when none).
  static String teamOf(Map<String, dynamic> data) =>
      (data[teamIdField] as String?)?.trim() ?? '';

  /// Document ID of a report's response for one service.
  static String idFor(String reportID, EmergencyType type) => '${reportID}_${type.name}';

  /// Document ID of the response of a FURTHER station of the same service
  /// (a same-department forward). The plain [idFor] id belongs to the first
  /// station of that service on the report.
  static String idForStation(String reportID, EmergencyType type, String serviceID) =>
      '${idFor(reportID, type)}_$serviceID';

  /// The responder's notes as a timeline (oldest first), skipping any entry
  /// without text.
  List<ResponderNote> get notes => ResponderNote.parseAll(responderNotes);

  /// The dispatcher's instructions as a timeline (oldest first), skipping
  /// any entry without text.
  List<DispatchNote> get dispatchInstructions =>
      DispatchNote.parseAll(dispatchNotes);

  /// The responder's uploads, newest first, skipping any entry without a URL.
  List<ResponderAttachment> get attachments =>
      ResponderAttachment.parseAll(responderAttachments);

  bool get hasAppUser => userID.isNotEmpty;
  bool get isUnrouted => routingStatus == 'unrouted';
  bool get hasResponder => assignedTo.isNotEmpty;
  bool get hasPartner => assignedPartnerID.isNotEmpty;
  bool get hasTeam => teamID.isNotEmpty;
  bool get isOpen => !status.isClosed;

  /// The reporter asked to cancel and this station has not answered yet.
  bool get hasCancelRequest => cancelRequestedAt != null && !status.isClosed;

  /// Parked while its responder works a higher-priority report.
  bool get isHeld => status == ReportStatus.held;

  /// A responder is assigned and this service is still live (dispatched or on
  /// scene): the only time a live position and ETA are worth showing.
  bool get isResponderTrackable =>
      hasResponder && (status == ReportStatus.dispatched || status == ReportStatus.onScene);

  /// A Firestore array field as a plain list. A missing, null or wrongly typed
  /// field reads as empty instead of throwing, so one odd document can never
  /// drop a whole response (and with it every note and file) from the stream.
  static List<dynamic> _list(Object? raw) =>
      raw is List ? List<dynamic>.from(raw) : const <dynamic>[];

  /// The stored `statusBeforeHold`, or null when absent / not a real stage.
  static ReportStatus? _stageBeforeHold(Object? raw) {
    if (raw is! String) return null;

    for (final status in ReportStatus.values) {
      if (status.name == raw && status != ReportStatus.held) return status;
    }

    return null;
  }

  /// Returns null when the service type can't be determined (neither the
  /// field nor the `{reportID}_{type}` id suffix names a known type), so the
  /// caller can skip the document rather than file it under the wrong service.
  static ResponseModel? tryFromMap(String id, Map<String, dynamic> map) {
    final type = tryParseEmergencyType(map['serviceType'] as String?) ??
        tryParseEmergencyType(id.contains('_') ? id.substring(id.lastIndexOf('_') + 1) : null);
    if (type == null) return null;

    DateTime? ts(String key) => (map[key] as Timestamp?)?.toDate();

    return ResponseModel(
      responseID: id,
      reportID: (map['reportID'] as String?) ?? (id.contains('_') ? id.substring(0, id.lastIndexOf('_')) : id),
      userID: map['userID'] as String? ?? '',
      serviceType: type,
      isPrimary: map['isPrimary'] == true,
      serviceID: map['serviceID'] as String? ?? '',
      serviceDistanceMeters: (map['serviceDistanceMeters'] as num?)?.toDouble(),
      routingStatus: map['routingStatus'] as String? ?? '',
      assignedTo: assigneeOf(map),
      assignedResponderName: (map[responderNameField] as String?)?.trim() ?? '',
      assignedPartnerID: partnerOf(map),
      assignedPartnerName: (map[partnerNameField] as String?)?.trim() ?? '',
      coResponderIDs: coResponderIdsOf(map),
      teamID: teamOf(map),
      participantIDs: _list(map['participantIDs']).whereType<String>().toList(),
      subLeaderID: (map['subLeaderID'] as String?)?.trim() ?? '',
      subLeaderCanUpdate: map['subLeaderCanUpdate'] == true,
      subLeaderCanViewMedical: map['subLeaderCanViewMedical'] == true,
      status: parseReportStatus(map['status'] as String?),
      createdAt: ts('createdAt'),
      acceptedAt: ts('acceptedAt'),
      dispatchedAt: ts('dispatchedAt'),
      arrivedAt: ts('arrivedAt'),
      heldAt: ts('heldAt'),
      statusBeforeHold: _stageBeforeHold(map['statusBeforeHold']),
      resolvedAt: ts('resolvedAt'),
      cancelRequestedAt: ts('cancelRequestedAt'),
      cancelledAt: ts('cancelledAt'),
      cancelledBy: map['cancelledBy'] as String? ?? '',
      etaSeconds: (map['etaSeconds'] as num?)?.toInt(),
      etaDistanceMeters: (map['etaDistanceMeters'] as num?)?.toDouble(),
      responderNotes: _list(map['responderNotes']),
      responderAttachments: _list(map['responderAttachments']),
      dispatchNotes: _list(map[dispatchNotesField]),
    );
  }
}
