import 'package:cloud_firestore/cloud_firestore.dart';
import '/services/clock/app_clock.dart';

import 'guidance_answer_model.dart';
import 'report_follow_up.dart';
import 'reporter_snapshot.dart';
import 'response_model.dart';
import 'service_status_summary.dart';
import '/enum/emergency_type.dart';
import '/enum/report_status.dart';
import '/enum/report_type.dart';
import '/enum/police_concern_type.dart';
import '/enum/fire_type.dart';
import '/enum/report_priority.dart';

class ReportModel {
  final String additionalInformation;
  // LEGACY (pre-responses). Removed once every screen reads `responses`.
  final String assignedAgencyID;

  // Denormalized name of the agency (emergency service) handling the report,
  // copied from the responder at dispatch time together with
  // [assignedAgencyID]. Kept so the table/map can show it without a lookup
  // and so history survives a station being renamed.
  final String assignedAgencyName;
  final List<dynamic> attachments;
  final DateTime createdAt;
  final String description;
  final GeoPoint location;
  final String referenceNumber;
  final String reportID;
  final DateTime? resolvedAt;

  final ReportStatus status;
  final EmergencyType emergencyType;
  final ReportType reportType;

  final String userID;
  final List<dynamic> victims;

  final List<GuidanceAnswerModel> guidanceAnswers;

  // Dispatch fields. The name is denormalized onto the report at dispatch
  // time, because a busy responder no longer appears in the "available
  // responders" list and we still want to show who was sent.
  final String assignedTo;
  final String assignedResponderName;

  // Police buddy system: the partner officer paired with [assignedTo] and
  // their display name. They live on the station's `responses` doc (copied
  // here by asSeenBy / withResponses) like the primary responder does.
  final String assignedPartnerID;
  final String assignedPartnerName;
  final DateTime? dispatchedAt;
  final DateTime? arrivedAt;

  // Only meaningful when emergencyType == EmergencyType.police; null for
  // fire/medical reports. Set by the reporting app, not dispatcher-editable.
  final PoliceConcernTypeEnum? policeConcernType;

  // Only meaningful when emergencyType == EmergencyType.fire; null for
  // police/medical reports and for fire reports filed before this field
  // existed. Set by the reporting app, like policeConcernType.
  final FireTypeEnum? fireType;

  // Dispatcher-adjustable. Defaults to medium when absent from Firestore
  // (e.g. reports created before this field existed).
  final ReportPriorityEnum priority;

  // Reports ingested by a dispatcher from an SMS (see IngestSmsReportViewModel).
  // [contactNumber] and [reporterName] are denormalized so a guest reporter
  // (no `users` account, so userID is '') still shows up properly. [source]
  // is '' for app-submitted reports and 'sms' for ingested ones.
  final String contactNumber;
  final String reporterName;
  final String source;

  // Free-text landmark near the incident ("beside the barangay hall"), typed
  // by the dispatcher in Log SMS Report. '' when absent.
  final String landmark;

  // Set by a dispatcher through the setReportPrankFlag Cloud Function (never
  // written directly from the browser; firestore.rules forbids it). Absent on
  // older documents and on reports filed by the mobile app, so it defaults to
  // false. Deliberately NOT part of toMap(): updateReport() overwrites with
  // toMap(), and a stale copy of this flag must never clobber a flag/unflag
  // that landed in the meantime.
  final bool isPrank;

  // When the prank flag was set (server timestamp). Null when not flagged.
  // Read-only, like [isPrank]; not part of toMap().
  final DateTime? prankFlaggedAt;

  // [prank dispute] Mirrored onto the report by the mobile disputePrankReport /
  // onPrankDisputeResolved functions: 'pending' | 'approved' | 'rejected', or
  // null when the reporter never disputed. Read-only; not part of toMap().
  final String? prankDisputeStatus;
  final String? prankDisputeNote;

  // [cancel] Report-level mirror written by the mobile cancel functions.
  // Read-only; not part of toMap().
  final DateTime? cancelRequestedAt;
  final DateTime? cancelledAt;

  // [address] The address the reporter confirmed on the report form (mobile
  // auto-fills it). Empty on older / SMS-ingested reports. Not part of toMap().
  final String address;

  // [responses] Station of the PRIMARY service (emergencyServices doc ID).
  // Set by the onReportCreated Cloud Function, or by the dispatcher's own
  // station for a Log SMS Report. Never written by updateReport(). '' when
  // unrouted. Each service's own station lives on its `responses` doc.
  final String serviceID;

  // [responses] 'unrouted' when no active station of the type exists (a Super
  // Admin must re-route). '' on documents that predate routing.
  final String routingStatus;

  // [responses] Services besides the primary one (incidentType). Each gets its
  // own `responses/{reportID}_{type}` document.
  final List<EmergencyType> secondaryServices;

  // Free-text description of where the incident is, from the reporting app.
  final String locationDescription;

  // [responses] Set when this report is "as seen by" one station (see
  // asSeenBy): that station's response, whose status/assignee/timestamps have
  // been copied onto the legacy fields below. Null for a raw report.
  final ResponseModel? response;

  // [responses] Every service's response to this report. Filled only for the
  // Super Admin (the one role that can read all of them); empty for a
  // dispatcher, who sees just their station's [response].
  final List<ResponseModel> allResponses;

  // [responses] The report's own derived status (the headline), kept when
  // [status] has been replaced by the station's response status.
  final ReportStatus? overallStatus;

  // [responses] What every service has published about its response (status
  // and assigned unit, never notes or attachments), copied onto the report by
  // the syncServiceStatuses Cloud Function. Read it through
  // [serviceStatusEntries], which adds this station's live response.
  final List<ServiceStatusSummary> publishedServiceStatuses;

  // [duplicates] Set ONLY by the routing Cloud Function (firestore.rules
  // forbids a client from writing it): the id of the earlier report from the
  // same reporter that this one was folded into. A merged report is kept as an
  // audit trail but is never routed, so it has no `responses` and no station
  // sees it; its content lives on in the target's [followUps].
  final String? mergedInto;

  // [duplicates] What the reporter (or the dispatcher, in Log SMS Report) said
  // about an earlier report when filing this one: "same incident as <id>" or
  // "this is a new incident". Written once, at create.
  final String? sameIncidentAs;
  final bool confirmedNewIncident;

  /// Where responders should head: the newest follow-up that carries a
  /// location, else the original pin. [location] stays the ORIGINAL pin.
  /// Mirrors the mobile app's ReportModel.currentLocation.
  GeoPoint get currentLocation {
    GeoPoint? best;
    DateTime? bestAt;
    for (final f in followUps) {
      final p = f.location;
      if (p == null) continue;
      final t = f.createdAt;
      if (best == null || (t != null && (bestAt == null || t.isAfter(bestAt)))) {
        best = p;
        bestAt = t;
      }
    }
    return best ?? location;
  }

  // [duplicates] Repeat reports from the same reporter folded into THIS report
  // (oldest first) and when the latest one arrived. Server-written.
  final List<ReportFollowUp> followUps;
  final DateTime? lastFollowUpAt;

  // [clustering] How many OTHER people reported the same type of incident
  // within 300 m in the last hour (flagged accounts and prank reports are not
  // counted). Server-written, and it only ever goes up. It never changes
  // routing or priority; it is a signal for the dispatcher ("count + 1 people
  // reported this"). 0 on reports that predate it or that no one corroborates.
  final int nearbyReportCount;

  // [snapshot] The reporter's name / contact number / profile address as they
  // were when the report was filed. Server-written once at creation and never
  // edited (see ReporterSnapshot), so it is deliberately NOT part of toMap()
  // or toSmsMap(): updateReport() must never touch it. Null for guests and
  // for reports that predate snapshots.
  final ReporterSnapshot? reporterSnapshot;

  // How precise the reported position is: the GPS horizontal accuracy, in
  // metres, as the reporting app measured it (the true position is within this
  // distance of [location] with roughly 68% confidence). Null for reports that
  // do not carry it (older app builds, SMS reports whose text had no Accuracy
  // line) or whose value is not a usable positive number. Set by the reporting
  // app, or typed from the SMS "Accuracy:" line in Log SMS Report (the only
  // place a dispatcher writes it, once, at create: it is in toSmsMap() but
  // never in toMap(), so editing a report can't change it).
  final double? locationAccuracy;

  // When the reporter's phone says the SMS was written (the "Date:" line of
  // the SMS, typed in Log SMS Report). Null for app reports and for SMS
  // reports logged without it. `createdAt` stays the time the dispatcher
  // logged it (server time), so response-time figures are unchanged.
  final DateTime? reportedAt;

  // Optional description of the suspect (appearance, name, vehicle...) on a
  // police report. The mobile app writes it on the report; Log SMS Report can
  // add it to a police SMS report at create. '' when none. Written once, so
  // it is in toSmsMap() but not toMap().
  final String suspectDescription;

  const ReportModel({
    required this.additionalInformation,
    this.assignedAgencyID = '',
    this.assignedAgencyName = '',
    required this.attachments,
    required this.createdAt,
    required this.description,
    required this.location,
    required this.referenceNumber,
    required this.reportID,
    this.resolvedAt,
    required this.status,
    required this.emergencyType,
    required this.reportType,
    required this.userID,
    required this.victims,
    required this.guidanceAnswers,
    this.assignedTo = '',
    this.assignedResponderName = '',
    this.assignedPartnerID = '',
    this.assignedPartnerName = '',
    this.dispatchedAt,
    this.arrivedAt,
    this.policeConcernType,
    this.fireType,
    this.priority = ReportPriorityEnum.medium,
    this.contactNumber = '',
    this.reporterName = '',
    this.source = '',
    this.landmark = '',
    this.isPrank = false,
    this.prankFlaggedAt,
    this.prankDisputeStatus,
    this.prankDisputeNote,
    this.cancelRequestedAt,
    this.cancelledAt,
    this.address = '',
    this.serviceID = '',
    this.routingStatus = '',
    this.secondaryServices = const [],
    this.locationDescription = '',
    this.response,
    this.allResponses = const [],
    this.overallStatus,
    this.publishedServiceStatuses = const [],
    this.mergedInto,
    this.sameIncidentAs,
    this.confirmedNewIncident = false,
    this.followUps = const [],
    this.lastFollowUpAt,
    this.nearbyReportCount = 0,
    this.reporterSnapshot,
    this.locationAccuracy,
    this.reportedAt,
    this.suspectDescription = '',
  });

  /// False for an SMS report logged for someone with no app account
  /// (userID is ''). Guard every `users/{userID}` lookup and every per-user
  /// action (prank strikes, reporter profile) with this; don't assume userID
  /// points at a users doc.
  bool get hasAppUser => userID.isNotEmpty;

  /// The reporter's name as it was when the report was filed, or null when
  /// nothing was captured. In order: the locked snapshot, then the name
  /// stored on the report itself (written at creation: SMS-ingested and
  /// legacy reports). Every table, dialog, map card, search and PDF prefers
  /// this over the live `users` name, so editing a profile later cannot
  /// rewrite history, whether the report is ongoing or resolved.
  String? get lockedReporterName {
    final s = reporterSnapshot;
    if (s != null && s.hasName) return s.fullName;

    final stored = reporterName.trim();

    return stored.isEmpty ? null : stored;
  }

  /// True when name / contact / address come from the locked snapshot.
  bool get hasReporterSnapshot => reporterSnapshot != null;

  /// Contact number to show: the snapshot's when one exists (even if empty,
  /// so a number added to the profile later cannot leak in), else the number
  /// stored on the report (SMS reports, legacy reports).
  String get reporterContactNumber =>
      reporterSnapshot?.contactNumber ?? contactNumber;

  /// A report can be exported to PDF only once it is final. Every single-
  /// report export button (dispatcher and Super Admin) keys off this, and it
  /// matches what the bulk-export checkboxes already allow.
  bool get canExportPdf => status == ReportStatus.resolved;

  /// A partner officer is paired with the assigned responder.
  bool get hasPartner => assignedPartnerID.isNotEmpty;

  /// Folded into an earlier report (see [mergedInto]). Never shown as an
  /// incident of its own.
  bool get isMerged => mergedInto != null;

  /// Repeat reports from the same reporter were added to this one.
  bool get hasFollowUps => followUps.isNotEmpty;

  /// Other people reported this incident too (see [nearbyReportCount]).
  bool get isCorroborated => nearbyReportCount > 0;

  /// Different people who reported this incident: this reporter plus the
  /// [nearbyReportCount] others.
  int get peopleReporting => nearbyReportCount + 1;

  /// The primary responder's name, falling back to their id for responses
  /// that predate stored names. '' when nobody is assigned.
  String get assignedPrimaryLabel =>
      assignedResponderName.isNotEmpty ? assignedResponderName : assignedTo;

  /// "Juan Dela Cruz & PO2 Pedro Santos", or just the primary when there is
  /// no partner. '' when nobody is assigned.
  String get assignedUnitLabel {
    final primary = assignedPrimaryLabel;
    if (primary.isEmpty) return '';
    if (assignedPartnerName.isEmpty) return primary;
    return '$primary & $assignedPartnerName';
  }

  /// No active station of the incident's type existed when it was filed.
  bool get isUnrouted => routingStatus == 'unrouted';

  /// The report's headline status (derived from all services' responses).
  ReportStatus get headlineStatus => overallStatus ?? status;

  /// This report as one station sees it: [status], [assignedTo],
  /// [dispatchedAt], [arrivedAt], [resolvedAt] and [assignedAgencyID] come
  /// from that station's [response] (the report no longer carries them), and
  /// the report's own status is kept in [overallStatus]. This is what lets
  /// the existing tables and dialogs keep reading `report.status` while the
  /// data lives on `responses`. [assignedResponderName] is the name stored on
  /// the response (empty on older ones; the repository then looks it up).
  ReportModel asSeenBy(ResponseModel r) {
    return ReportModel(
      additionalInformation: additionalInformation,
      assignedAgencyID: r.serviceID,
      assignedAgencyName: assignedAgencyName,
      attachments: attachments,
      createdAt: createdAt,
      description: description,
      location: location,
      referenceNumber: referenceNumber,
      reportID: reportID,
      resolvedAt: r.resolvedAt,
      status: r.status,
      emergencyType: emergencyType,
      reportType: reportType,
      userID: userID,
      victims: victims,
      guidanceAnswers: guidanceAnswers,
      assignedTo: r.assignedTo,
      assignedResponderName: r.assignedResponderName,
      assignedPartnerID: r.assignedPartnerID,
      assignedPartnerName: r.assignedPartnerName,
      dispatchedAt: r.dispatchedAt,
      arrivedAt: r.arrivedAt,
      policeConcernType: policeConcernType,
      fireType: fireType,
      priority: priority,
      contactNumber: contactNumber,
      reporterName: reporterName,
      source: source,
      landmark: landmark,
      isPrank: isPrank,
      prankFlaggedAt: prankFlaggedAt,
      prankDisputeStatus: prankDisputeStatus,
      prankDisputeNote: prankDisputeNote,
      cancelRequestedAt: cancelRequestedAt,
      cancelledAt: cancelledAt,
      address: address,
      serviceID: serviceID,
      routingStatus: routingStatus,
      secondaryServices: secondaryServices,
      locationDescription: locationDescription,
      response: r,
      overallStatus: overallStatus ?? status,
      publishedServiceStatuses: publishedServiceStatuses,
      mergedInto: mergedInto,
      sameIncidentAs: sameIncidentAs,
      confirmedNewIncident: confirmedNewIncident,
      followUps: followUps,
      lastFollowUpAt: lastFollowUpAt,
      nearbyReportCount: nearbyReportCount,
      reporterSnapshot: reporterSnapshot,
      locationAccuracy: locationAccuracy,
      reportedAt: reportedAt,
      suspectDescription: suspectDescription,
    );
  }

  /// The responses that no station could be found for (Super Admin).
  List<ResponseModel> get unroutedResponses =>
      allResponses.where((r) => r.isUnrouted).toList();

  /// Super Admin view: this report with all of its [responses] attached.
  /// The report keeps its own derived [status] and [resolvedAt] (the headline
  /// over every service), while responder, agency and the dispatch/arrival
  /// times come from the PRIMARY service's response so the global table,
  /// search and map keep working. [stationNames] maps station id -> name.
  ReportModel withResponses(
    List<ResponseModel> responses, {
    Map<String, String> stationNames = const {},
  }) {
    if (responses.isEmpty) return this;

    final sorted = [...responses]..sort((a, b) {
        if (a.isPrimary != b.isPrimary) return a.isPrimary ? -1 : 1;
        return a.serviceType.name.compareTo(b.serviceType.name);
      });
    final primary = sorted.first;

    return copyWith(
      allResponses: sorted,
      assignedAgencyID: primary.serviceID,
      assignedAgencyName: stationNames[primary.serviceID] ?? '',
      assignedTo: primary.assignedTo,
      assignedResponderName: primary.assignedResponderName,
      assignedPartnerID: primary.assignedPartnerID,
      assignedPartnerName: primary.assignedPartnerName,
      dispatchedAt: primary.dispatchedAt,
      arrivedAt: primary.arrivedAt,
    );
  }

  /// Every service involved: the primary incident type plus the secondary ones.
  List<EmergencyType> get involvedServices => [emergencyType, ...secondaryServices];

  /// Every service's progress on this incident, primary first: the published
  /// summaries, with this station's own live [response] taking precedence.
  List<ServiceStatusSummary> get serviceStatusEntries =>
      ServiceStatusSummary.merge(
        primary: emergencyType,
        secondary: secondaryServices,
        published: publishedServiceStatuses,
        own: response,
      );

  /// What to show for the handling agency: its name, else the raw ID (reports
  /// dispatched before names were stored), else empty.
  String get assignedAgencyLabel =>
      assignedAgencyName.isNotEmpty ? assignedAgencyName : assignedAgencyID;

  /// A responder is assigned and the incident is still live (dispatched or
  /// on scene): the only time a live position and ETA are worth showing.
  /// Gates the "Track Responder" actions in the table and detail dialog.
  bool get isResponderTrackable =>
      assignedTo.isNotEmpty &&
      (status == ReportStatus.dispatched || status == ReportStatus.onScene);

  factory ReportModel.fromMap(Map<String, dynamic> map, String documentId) {
    final guidanceAnswersData = map['guidanceAnswers'];

    return ReportModel(
      additionalInformation: map['additionalInformation'] as String? ?? '',
      assignedAgencyID: map['assignedAgencyID'] as String? ?? '',
      assignedAgencyName: map['assignedAgencyName'] as String? ?? '',
      attachments: List<dynamic>.from(map['attachments'] ?? const []),
      // createdAt is a server timestamp on ingested reports, and it reads as
      // null in the local snapshot that fires before the server confirms the
      // write. Fall back to now() so that snapshot doesn't throw.
      createdAt: (map['createdAt'] as Timestamp?)?.toDate() ?? AppClock.now(),
      description: map['description'] as String? ?? '',
      location: map['location'] as GeoPoint,
      referenceNumber: map['referenceNumber'] as String? ?? '',
      reportID: map['reportID'] as String? ?? documentId,
      resolvedAt: (map['resolvedAt'] as Timestamp?)?.toDate(),
      status: _reportStatusFromString(map['status'] as String?),
      emergencyType: _emergencyTypeFromString(map['incidentType'] as String?),
      reportType: _reportTypeFromString(map['reportType'] as String?),
      userID: map['userID'] as String? ?? '',
      victims: List<dynamic>.from(map['victims'] ?? const []),
      guidanceAnswers: guidanceAnswersData is List
          ? guidanceAnswersData
                .whereType<Map>()
                .map((item) => GuidanceAnswerModel.fromMap(Map<String, dynamic>.from(item)))
                .toList()
          : const [],
      // Falls back to the legacy 'responderID' field for documents written
      // before this rename. New writes (see toMap) only ever set
      // 'assignedTo' — anything outside this app still reading
      // 'responderID' directly won't see future assignments.
      assignedTo: (map['assignedTo'] as String?) ??
          (map['responderID'] as String?) ??
          '',
      assignedResponderName: map['assignedResponderName'] as String? ?? '',
      assignedPartnerID: map['assignedPartnerID'] as String? ?? '',
      assignedPartnerName: map['assignedPartnerName'] as String? ?? '',
      dispatchedAt: (map['dispatchedAt'] as Timestamp?)?.toDate(),
      arrivedAt: (map['arrivedAt'] as Timestamp?)?.toDate(),
      policeConcernType: _policeConcernTypeFromString(map['policeConcernType'] as String?),
      fireType: FireTypeEnum.tryParse(map['fireType'] as String?),
      priority: _reportPriorityFromString(map['priority'] as String?),
      contactNumber: map['contactNumber'] as String? ?? '',
      reporterName: map['reporterName'] as String? ?? '',
      source: map['source'] as String? ?? '',
      landmark: map['landmark'] as String? ?? '',
      isPrank: map['isPrank'] == true,
      prankFlaggedAt: (map['prankFlaggedAt'] as Timestamp?)?.toDate(),
      prankDisputeStatus: _nonEmptyString(map['prankDisputeStatus']),
      prankDisputeNote: _nonEmptyString(map['prankDisputeNote']),
      cancelRequestedAt: (map['cancelRequestedAt'] as Timestamp?)?.toDate(),
      cancelledAt: (map['cancelledAt'] as Timestamp?)?.toDate(),
      address: (map['address'] as String?)?.trim() ?? '',
      serviceID: map['serviceID'] as String? ?? '',
      routingStatus: map['routingStatus'] as String? ?? '',
      secondaryServices: [
        for (final s in (map['secondaryServices'] as List<dynamic>? ?? const []))
          if (tryParseEmergencyType(s as String?) case final type?) type,
      ],
      locationDescription: map['locationDescription'] as String? ?? '',
      publishedServiceStatuses:
          ServiceStatusSummary.parseAll(map['serviceStatuses']),
      mergedInto: _nonEmptyString(map['mergedInto']),
      sameIncidentAs: _nonEmptyString(map['sameIncidentAs']),
      confirmedNewIncident: map['confirmedNewIncident'] == true,
      followUps: ReportFollowUp.parseAll(map['followUps']),
      lastFollowUpAt: (map['lastFollowUpAt'] as Timestamp?)?.toDate(),
      nearbyReportCount: _nonNegativeInt(map['nearbyReportCount']),
      reporterSnapshot: ReporterSnapshot.tryParse(map['reporterSnapshot']),
      locationAccuracy: parseLocationAccuracy(map['locationAccuracy']),
      reportedAt: (map['reportedAt'] as Timestamp?)?.toDate(),
      suspectDescription: (map['suspectDescription'] as String?)?.trim() ?? '',
    );
  }

  /// `locationAccuracy` as stored: Firestore returns a double or an int
  /// depending on how it was written. Anything that is not a finite number
  /// above zero (missing, null, 0, negative, NaN, text) means "unknown".
  static double? parseLocationAccuracy(Object? value) {
    if (value is! num) return null;

    final meters = value.toDouble();

    return meters.isFinite && meters > 0 ? meters : null;
  }

  static String? _nonEmptyString(Object? value) {
    if (value is! String) return null;
    final trimmed = value.trim();
    return trimmed.isEmpty ? null : trimmed;
  }

  /// Firestore hands numbers back as int or double depending on how they were
  /// written; a missing, odd or negative value counts as 0.
  static int _nonNegativeInt(Object? value) {
    if (value is! num) return 0;
    final n = value.toInt();
    return n < 0 ? 0 : n;
  }

  /// Used by updateReport(). Deliberately leaves out everything that firestore
  /// rules reserve for other writers, because a stale or newly-added key makes
  /// the whole update fail:
  ///  - per-service fields (status, resolvedAt, assignedTo, dispatchedAt,
  ///    arrivedAt, notes, attachments) live on `responses` and `status` /
  ///    `resolvedAt` are derived by a Cloud Function;
  ///  - routing fields (serviceID, routingStatus) are server-owned.
  Map<String, dynamic> toMap() {
    return {
      'additionalInformation': additionalInformation,
      'attachments': attachments,
      'createdAt': Timestamp.fromDate(createdAt),
      'description': description,
      'location': location,
      'referenceNumber': referenceNumber,
      'reportID': reportID,
      'incidentType': emergencyType.name,
      'reportType': reportType.wireValue,
      'userID': userID,
      'victims': victims,
      'guidanceAnswers': guidanceAnswers.map((answer) => answer.toMap()).toList(),
      'policeConcernType': policeConcernType?.name,
      'fireType': fireType?.name,
      'priority': priority.name,
      'contactNumber': contactNumber,
      'reporterName': reporterName,
      'source': source,
      if (landmark.isNotEmpty) 'landmark': landmark,
    };
  }

  /// The document written by Log SMS Report: the shared incident only, plus
  /// the extras the web app needs ([landmark], and [contactNumber] /
  /// [reporterName] so a guest reporter still shows up). [serviceID] is the
  /// dispatcher's own station: the onReportCreated function keeps it for the
  /// primary response instead of re-routing. Per-service fields (assignedTo,
  /// notes, attachments, resolvedAt) are NOT written; they live on `responses`.
  /// createdAt is replaced by a server timestamp in the repository.
  Map<String, dynamic> toSmsMap() {
    return {
      'createdAt': Timestamp.fromDate(createdAt),
      'guidanceAnswers': guidanceAnswers.map((a) => a.toMap()).toList(),
      'incidentType': emergencyType.name,
      'location': location,
      'policeConcernType': policeConcernType?.name,
      'fireType': fireType?.name,
      'priority': priority.name,
      'referenceNumber': referenceNumber,
      'reportID': reportID,
      'reportType': ReportType.sms.wireValue,
      'status': status.name,
      'userID': userID,
      'serviceID': serviceID,
      'secondaryServices': secondaryServices.map((s) => s.name).toList(),
      'landmark': landmark,
      'contactNumber': contactNumber,
      'reporterName': reporterName,
      'isPrank': false,
      // Typed from the SMS text; each is written only when it was entered.
      if (locationAccuracy != null) 'locationAccuracy': locationAccuracy,
      if (reportedAt != null) 'reportedAt': Timestamp.fromDate(reportedAt!),
      if (suspectDescription.isNotEmpty) 'suspectDescription': suspectDescription,
      // [duplicates] The routing function reads these two to decide whether to
      // fold this report into the reporter's earlier one. At most one is set.
      if (sameIncidentAs != null) 'sameIncidentAs': sameIncidentAs,
      if (confirmedNewIncident) 'confirmedNewIncident': true,
    };
  }

  /// The document written by Log Walk-in Report: the shared incident only,
  /// for a person who reported in person at the station.
  ///
  /// Same contract as [toSmsMap]: [serviceID] is the dispatcher's own station
  /// (the onReportCreated function keeps it for the primary response, which it
  /// writes as `responses/{reportID}_{incidentType}`), and [secondaryServices]
  /// lists the extra services it must also create a response for. Per-service
  /// fields live on `responses` and are NOT written here.
  ///
  /// The reporter is a guest (`userID` is empty), so [reporterName] and
  /// [contactNumber] carry who they are. A police report is non-emergency
  /// exactly when [policeConcernType] is set, and a fire report records its
  /// [fireType]; both are null otherwise. createdAt is replaced by a server
  /// timestamp in the repository.
  Map<String, dynamic> toWalkInMap() {
    return {
      'createdAt': Timestamp.fromDate(createdAt),
      'description': description,
      'guidanceAnswers': const <Map<String, dynamic>>[],
      'incidentType': emergencyType.name,
      'location': location,
      'policeConcernType': policeConcernType?.name,
      'fireType': fireType?.name,
      'priority': priority.name,
      'referenceNumber': referenceNumber,
      'reportID': reportID,
      'reportType': ReportType.walkIn.wireValue,
      'status': status.name,
      'userID': '',
      'serviceID': serviceID,
      'secondaryServices': secondaryServices.map((s) => s.name).toList(),
      'landmark': landmark,
      'contactNumber': contactNumber,
      'reporterName': reporterName,
      'isPrank': false,
    };
  }

  ReportModel copyWith({
    String? additionalInformation,
    String? assignedAgencyID,
    String? assignedAgencyName,
    List<dynamic>? attachments,
    DateTime? createdAt,
    String? description,
    GeoPoint? location,
    String? referenceNumber,
    String? reportID,
    DateTime? resolvedAt,
    ReportStatus? status,
    EmergencyType? emergencyType,
    ReportType? reportType,
    String? userID,
    List<dynamic>? victims,
    List<GuidanceAnswerModel>? guidanceAnswers,
    String? assignedTo,
    String? assignedResponderName,
    String? assignedPartnerID,
    String? assignedPartnerName,
    DateTime? dispatchedAt,
    DateTime? arrivedAt,
    PoliceConcernTypeEnum? policeConcernType,
    FireTypeEnum? fireType,
    ReportPriorityEnum? priority,
    String? contactNumber,
    String? reporterName,
    String? source,
    String? landmark,
    bool? isPrank,
    DateTime? prankFlaggedAt,
    String? prankDisputeStatus,
    String? prankDisputeNote,
    DateTime? cancelRequestedAt,
    DateTime? cancelledAt,
    String? address,
    String? serviceID,
    String? routingStatus,
    List<EmergencyType>? secondaryServices,
    String? locationDescription,
    ResponseModel? response,
    List<ResponseModel>? allResponses,
    ReportStatus? overallStatus,
    List<ServiceStatusSummary>? publishedServiceStatuses,
    String? mergedInto,
    String? sameIncidentAs,
    bool? confirmedNewIncident,
    List<ReportFollowUp>? followUps,
    DateTime? lastFollowUpAt,
    int? nearbyReportCount,
    ReporterSnapshot? reporterSnapshot,
    double? locationAccuracy,
    DateTime? reportedAt,
    String? suspectDescription,
  }) {
    return ReportModel(
      additionalInformation: additionalInformation ?? this.additionalInformation,
      assignedAgencyID: assignedAgencyID ?? this.assignedAgencyID,
      assignedAgencyName: assignedAgencyName ?? this.assignedAgencyName,
      attachments: attachments ?? this.attachments,
      createdAt: createdAt ?? this.createdAt,
      description: description ?? this.description,
      location: location ?? this.location,
      referenceNumber: referenceNumber ?? this.referenceNumber,
      reportID: reportID ?? this.reportID,
      resolvedAt: resolvedAt ?? this.resolvedAt,
      status: status ?? this.status,
      emergencyType: emergencyType ?? this.emergencyType,
      reportType: reportType ?? this.reportType,
      userID: userID ?? this.userID,
      victims: victims ?? this.victims,
      guidanceAnswers: guidanceAnswers ?? this.guidanceAnswers,
      assignedTo: assignedTo ?? this.assignedTo,
      assignedResponderName: assignedResponderName ?? this.assignedResponderName,
      assignedPartnerID: assignedPartnerID ?? this.assignedPartnerID,
      assignedPartnerName: assignedPartnerName ?? this.assignedPartnerName,
      dispatchedAt: dispatchedAt ?? this.dispatchedAt,
      arrivedAt: arrivedAt ?? this.arrivedAt,
      policeConcernType: policeConcernType ?? this.policeConcernType,
      fireType: fireType ?? this.fireType,
      priority: priority ?? this.priority,
      contactNumber: contactNumber ?? this.contactNumber,
      reporterName: reporterName ?? this.reporterName,
      source: source ?? this.source,
      landmark: landmark ?? this.landmark,
      isPrank: isPrank ?? this.isPrank,
      prankFlaggedAt: prankFlaggedAt ?? this.prankFlaggedAt,
      prankDisputeStatus: prankDisputeStatus ?? this.prankDisputeStatus,
      prankDisputeNote: prankDisputeNote ?? this.prankDisputeNote,
      cancelRequestedAt: cancelRequestedAt ?? this.cancelRequestedAt,
      cancelledAt: cancelledAt ?? this.cancelledAt,
      address: address ?? this.address,
      serviceID: serviceID ?? this.serviceID,
      routingStatus: routingStatus ?? this.routingStatus,
      secondaryServices: secondaryServices ?? this.secondaryServices,
      locationDescription: locationDescription ?? this.locationDescription,
      response: response ?? this.response,
      allResponses: allResponses ?? this.allResponses,
      overallStatus: overallStatus ?? this.overallStatus,
      publishedServiceStatuses:
          publishedServiceStatuses ?? this.publishedServiceStatuses,
      mergedInto: mergedInto ?? this.mergedInto,
      sameIncidentAs: sameIncidentAs ?? this.sameIncidentAs,
      confirmedNewIncident: confirmedNewIncident ?? this.confirmedNewIncident,
      followUps: followUps ?? this.followUps,
      lastFollowUpAt: lastFollowUpAt ?? this.lastFollowUpAt,
      nearbyReportCount: nearbyReportCount ?? this.nearbyReportCount,
      reporterSnapshot: reporterSnapshot ?? this.reporterSnapshot,
      locationAccuracy: locationAccuracy ?? this.locationAccuracy,
      reportedAt: reportedAt ?? this.reportedAt,
      suspectDescription: suspectDescription ?? this.suspectDescription,
    );
  }

  static EmergencyType _emergencyTypeFromString(String? value) {
    switch (value) {
      case 'medical': return EmergencyType.medical;
      case 'fire': return EmergencyType.fire;
      case 'police': return EmergencyType.police;
      default: return EmergencyType.medical;
    }
  }

  static ReportType _reportTypeFromString(String? value) =>
      parseReportType(value);

  static ReportStatus _reportStatusFromString(String? value) =>
      parseReportStatus(value);

  static PoliceConcernTypeEnum? _policeConcernTypeFromString(String? value) {
    if (value == null) return null;
    return PoliceConcernTypeEnum.values.firstWhere(
      (type) => type.name == value,
      orElse: () => PoliceConcernTypeEnum.other,
    );
  }

  static ReportPriorityEnum _reportPriorityFromString(String? value) {
    switch (value?.trim().toLowerCase()) {
      case 'low': return ReportPriorityEnum.low;
      case 'medium': return ReportPriorityEnum.medium;
      case 'high': return ReportPriorityEnum.high;
      case 'critical': return ReportPriorityEnum.critical;
      default: return ReportPriorityEnum.medium;
    }
  }
}