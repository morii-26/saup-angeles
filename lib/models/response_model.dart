import 'package:cloud_firestore/cloud_firestore.dart';

import '/enum/emergency_type.dart';
import '/enum/report_status.dart';
import 'dispatch_note.dart';
import 'responder_attachment.dart';
import 'responder_note.dart';

/// A responder sent along with the primary because they crew the same vehicle
/// (see ResponseModel.coResponders).
class CoResponder {
  final String id;
  final String name;

  const CoResponder({required this.id, this.name = ''});

  static List<CoResponder> parseAll(Object? raw) {
    if (raw is! List) return const [];

    final result = <CoResponder>[];

    for (final entry in raw) {
      if (entry is! Map) continue;

      final id = (entry['responderID'] as String?)?.trim() ?? '';

      if (id.isEmpty) continue;

      result.add(
        CoResponder(
          id: id,
          name: (entry['responderName'] as String?)?.trim() ?? '',
        ),
      );
    }

    return result;
  }
}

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

  /// Vehicle co-dispatch. When the primary responder crews a vehicle, the
  /// whole crew is sent with them: the vehicle (id, name, plate) and the
  /// OTHER crew members (ids for queries and rules, id + name for display)
  /// are stored here at dispatch. Empty when the primary was sent without a
  /// vehicle, or nobody else on the crew could be sent.
  final String assignedVehicleID;
  final String assignedVehicleName;
  final String assignedVehiclePlate;
  final List<String> coResponderIDs;
  final List<CoResponder> coResponders;
  final ReportStatus status;
  final DateTime? createdAt;
  final DateTime? acceptedAt;
  final DateTime? dispatchedAt;
  final DateTime? arrivedAt;
  final DateTime? resolvedAt;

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
    this.assignedVehicleID = '',
    this.assignedVehicleName = '',
    this.assignedVehiclePlate = '',
    this.coResponderIDs = const [],
    this.coResponders = const [],
    this.status = ReportStatus.pending,
    this.createdAt,
    this.acceptedAt,
    this.dispatchedAt,
    this.arrivedAt,
    this.resolvedAt,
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

  /// Firestore fields written by vehicle co-dispatch.
  static const vehicleIdField = 'assignedVehicleID';
  static const vehicleNameField = 'assignedVehicleName';
  static const vehiclePlateField = 'assignedVehiclePlate';
  static const coResponderIdsField = 'coResponderIDs';
  static const coRespondersField = 'coResponders';

  /// The co-dispatched responder ids of a raw response document.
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

  /// Document ID of a report's response for one service.
  static String idFor(String reportID, EmergencyType type) => '${reportID}_${type.name}';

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
  bool get hasCoResponders => coResponderIDs.isNotEmpty;
  bool get isOpen => status != ReportStatus.resolved;

  /// A responder is assigned and this service is still live (dispatched or on
  /// scene): the only time a live position and ETA are worth showing.
  bool get isResponderTrackable =>
      hasResponder && (status == ReportStatus.dispatched || status == ReportStatus.onScene);

  /// A Firestore array field as a plain list. A missing, null or wrongly typed
  /// field reads as empty instead of throwing, so one odd document can never
  /// drop a whole response (and with it every note and file) from the stream.
  static List<dynamic> _list(Object? raw) =>
      raw is List ? List<dynamic>.from(raw) : const <dynamic>[];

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
      assignedVehicleID: (map[vehicleIdField] as String?)?.trim() ?? '',
      assignedVehicleName: (map[vehicleNameField] as String?)?.trim() ?? '',
      assignedVehiclePlate: (map[vehiclePlateField] as String?)?.trim() ?? '',
      coResponderIDs: coResponderIdsOf(map),
      coResponders: CoResponder.parseAll(map[coRespondersField]),
      status: parseReportStatus(map['status'] as String?),
      createdAt: ts('createdAt'),
      acceptedAt: ts('acceptedAt'),
      dispatchedAt: ts('dispatchedAt'),
      arrivedAt: ts('arrivedAt'),
      resolvedAt: ts('resolvedAt'),
      etaSeconds: (map['etaSeconds'] as num?)?.toInt(),
      etaDistanceMeters: (map['etaDistanceMeters'] as num?)?.toDouble(),
      responderNotes: _list(map['responderNotes']),
      responderAttachments: _list(map['responderAttachments']),
      dispatchNotes: _list(map[dispatchNotesField]),
    );
  }
}
