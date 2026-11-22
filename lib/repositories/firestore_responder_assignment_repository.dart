import 'package:cloud_firestore/cloud_firestore.dart';
import '/services/clock/app_clock.dart';
import 'package:flutter/foundation.dart';

import '/enum/emergency_type.dart';
import '/enum/report_status.dart';
import '/models/active_assignment.dart';
import '/models/dispatch_note.dart';
import '/models/responder_model.dart';
import '/models/response_model.dart';
import '/utils/response_ref.dart';
import 'responder_assignment_repository.dart';

class FirestoreResponderAssignmentRepository
    implements ResponderAssignmentRepository {
  // Fields this feature adds to `responders/{uid}`. Everything else
  // (department, isActive, fullName, ...) already exists.
  //
  //   isAvailable     bool    false while dispatched. Missing = available,
  //                           so existing responders need no backfill.
  //   currentReportID string  set on dispatch, removed on release.
  //
  // Release happens in the responder mobile app (not this dashboard): it
  // must set isAvailable back to true and delete currentReportID on the
  // responder. Reassigning from here frees the previous responder itself.
  static const _availabilityField = 'isAvailable';

  // Duty roster flag (missing = on duty). Separate from the lock above: it is
  // never written by dispatch or release, only by the duty switch.
  static const _dutyField = 'isOnDuty';
  static const _currentReportField = 'currentReportID';

  final FirebaseFirestore _firestore;

  /// The signed-in dispatcher's department. Only responders of this
  /// department (and, see [agencyId], this agency) are listed or
  /// dispatchable.
  final EmergencyType department;

  /// The signed-in dispatcher's agency (UserModel.assignedAgencyID). When
  /// set, a dispatcher can only list and dispatch responders from that same
  /// agency. Empty only for dispatchers created before agencies existed;
  /// those fall back to department-wide dispatching so they aren't locked
  /// out.
  final String agencyId;

  /// The signed-in dispatcher's uid and display name, written on each
  /// dispatch note as its author. firestore.rules require `authorID` to equal
  /// the caller's auth uid.
  final String dispatcherId;
  final String dispatcherName;

  FirestoreResponderAssignmentRepository({
    required this.department,
    this.agencyId = '',
    this.dispatcherId = '',
    this.dispatcherName = '',
    FirebaseFirestore? firestore,
  }) : _firestore = firestore ?? FirebaseFirestore.instance;

  CollectionReference<Map<String, dynamic>> get _responsesCollection =>
      _firestore.collection('responses');

  CollectionReference<Map<String, dynamic>> get _respondersCollection =>
      _firestore.collection('responders');

  /// A responder's station: `serviceID` (what firestore.rules read), falling
  /// back to the legacy `assignedAgencyID` until the backfill has run.
  String _stationOf(Map<String, dynamic> data) {
    final serviceID = _trimmedString(data['serviceID']);
    return serviceID.isNotEmpty
        ? serviceID
        : _trimmedString(data['assignedAgencyID']);
  }

  String _trimmedString(Object? value) =>
      value is String ? value.trim() : '';

  /// Equality filters only (department, isActive, and the agency when the
  /// dispatcher has one): no composite index needed.
  Query<Map<String, dynamic>> get _activeDepartmentRespondersQuery {
    final query = _respondersCollection
        .where('department', isEqualTo: department.name)
        .where('isActive', isEqualTo: true);

    return agencyId.isEmpty
        ? query
        : query.where('assignedAgencyID', isEqualTo: agencyId);
  }

  List<ResponderModel> _parseResponders(
    QuerySnapshot<Map<String, dynamic>> snapshot,
  ) {
    final responders = <ResponderModel>[];

    for (final doc in snapshot.docs) {
      try {
        responders.add(ResponderModel.fromMap(doc.data(), doc.id));
      } catch (e) {
        // One malformed document (e.g. an unknown role) shouldn't take
        // the whole list down.
        debugPrint('[RESPONDERS] Skipping ${doc.id}: $e');
      }
    }

    return responders;
  }

  /// Partner officers (buddy system) are non-login profiles in the same
  /// collection. They are never "units": they can't be dispatched on their
  /// own and must not count towards Available / Dispatched Units. Filtered
  /// client-side because Firestore can't query "field missing" (accounts
  /// don't carry accountType).
  List<ResponderModel> _accountsOnly(List<ResponderModel> responders) =>
      responders.where((r) => !r.isPartner).toList();

  @override
  Stream<List<ResponderModel>> watchAvailablePartners() {
    // The buddy system is a police workflow.
    if (department != EmergencyType.police) {
      return Stream.value(const <ResponderModel>[]);
    }

    // Equality filters only (department, isActive, agency, accountType): no
    // composite index needed. isAvailable is filtered client-side for the
    // same reason as watchAvailableResponders.
    return _activeDepartmentRespondersQuery
        .where('accountType', isEqualTo: ResponderModel.partnerAccountType)
        .snapshots()
        .map((snapshot) {
      final partners = _parseResponders(snapshot)
          .where((r) => r.isPartner && r.isOnDuty && r.isAvailable)
          .toList();

      partners.sort(
        (a, b) => a.fullName.toLowerCase().compareTo(b.fullName.toLowerCase()),
      );

      return partners;
    });
  }

  Future<void> confirmCancelRequest(String responseId) =>
  _firestore.collection('responses').doc(responseId).update({
    'status': 'cancelled',
    'cancelledBy': 'dispatcher',
    'cancelledAt': FieldValue.serverTimestamp(),
    'heldAt': FieldValue.delete(),            // harmless if absent
    'statusBeforeHold': FieldValue.delete(),
  });

Future<void> declineCancelRequest(String responseId) =>
  _firestore.collection('responses').doc(responseId).update({
    'cancelRequestedAt': FieldValue.delete(),
  });

  @override
  Stream<List<ResponderModel>> watchAvailableResponders() {
    // `isOnDuty` and `isAvailable` are filtered client-side because Firestore
    // can't query "field missing", and existing responders don't have the
    // fields yet (= on duty, available). The stream still updates live:
    // flipping either on a document re-emits the snapshot, and the responder
    // drops out.
    return _activeDepartmentRespondersQuery.snapshots().map((snapshot) {
      // A non-loginable responder is never offered as the PRIMARY: nobody
      // could update the response from the field.
      final responders = _accountsOnly(_parseResponders(snapshot))
          .where((r) => r.isOnDuty && r.isAvailable && r.canLogin)
          .toList();

      responders.sort(
        (a, b) => a.fullName.toLowerCase().compareTo(b.fullName.toLowerCase()),
      );

      debugPrint(
        '[RESPONDERS] ${responders.length} available '
        '(department: ${department.name})',
      );

      return responders;
    });
  }

  @override
  Stream<List<ResponderModel>> watchActiveResponders() {
    return _activeDepartmentRespondersQuery
        .snapshots()
        .map((snapshot) => _accountsOnly(_parseResponders(snapshot)));
  }

  @override
  Stream<List<ActiveAssignment>> watchReassignableAssignments() {
    if (agencyId.isEmpty) return Stream.value(const <ActiveAssignment>[]);

    // serviceID equality is what firestore.rules need to prove the read; the
    // status filter is an `in`, served by merging single-field indexes.
    return _responsesCollection
        .where('serviceID', isEqualTo: agencyId)
        .where(
          'status',
          whereIn: [ReportStatus.accepted.name, ReportStatus.dispatched.name],
        )
        .snapshots()
        .map((snapshot) {
      final assignments = <ActiveAssignment>[];

      for (final doc in snapshot.docs) {
        final data = doc.data();
        final responderId = ResponseModel.assigneeOf(data);

        if (responderId.isEmpty) continue;

        // A team case is not movable: the leader would leave the team behind.
        if (ResponseModel.teamOf(data).isNotEmpty) continue;

        var reportId = _trimmedString(data['reportID']);

        if (reportId.isEmpty) {
          final cut = doc.id.lastIndexOf('_');
          reportId = cut > 0 ? doc.id.substring(0, cut) : doc.id;
        }

        assignments.add(
          ActiveAssignment(
            reportId: reportId,
            responderId: responderId,
            responderName: _trimmedString(data[ResponseModel.responderNameField]),
            status: parseReportStatus(data['status'] as String?),
            partnerId: ResponseModel.partnerOf(data),
            partnerName: _trimmedString(data[ResponseModel.partnerNameField]),
          ),
        );
      }

      assignments.sort(
        (a, b) => a.responderName
            .toLowerCase()
            .compareTo(b.responderName.toLowerCase()),
      );

      return assignments;
    });
  }

  /// This station's response on [reportId]: `{reportID}_{type}`, or
  /// `{reportID}_{type}_{agencyId}` when the station was forwarded to by
  /// another station of its own department (see resolveStationResponseRef).
  Future<DocumentReference<Map<String, dynamic>>> _ownResponseRef(
    String reportId,
  ) =>
      resolveStationResponseRef(
        responses: _responsesCollection,
        reportId: reportId,
        department: department,
        serviceID: agencyId,
      );

  @override
  Future<void> addDispatchNote({
    required String reportId,
    required String text,
  }) async {
    var noteText = text.trim();

    if (noteText.isEmpty) {
      throw const DispatchNoteException('Write a note first.');
    }

    // Same cap firestore.rules enforce.
    if (noteText.length > DispatchNote.maxLength) {
      noteText = noteText.substring(0, DispatchNote.maxLength);
    }

    if (dispatcherId.isEmpty) {
      throw const DispatchNoteException('You are not signed in as a dispatcher.');
    }

    final responseRef = await _ownResponseRef(reportId);

    await _firestore.runTransaction<void>((transaction) async {
      final snap = await transaction.get(responseRef);
      final data = snap.data();

      if (!snap.exists || data == null) {
        throw const DispatchNoteException(
          'This station has no response on this report.',
        );
      }

      if (agencyId.isEmpty || _trimmedString(data['serviceID']) != agencyId) {
        throw const DispatchNoteException(
          'This report is routed to another station.',
        );
      }

      if (data['status'] == ReportStatus.resolved.name) {
        throw const DispatchNoteException(
          'This response is resolved, so notes can no longer be added.',
        );
      }

      // Append to the list this transaction just read (no arrayUnion: a
      // server timestamp is not allowed inside an array, and the rules check
      // that exactly one entry was added).
      final existing = data[ResponseModel.dispatchNotesField];

      final entry = DispatchNote(
        authorID: dispatcherId,
        authorName: dispatcherName,
        responderID: ResponseModel.assigneeOf(data),
        responderName: _trimmedString(data[ResponseModel.responderNameField]),
        text: noteText,
      ).toMap(Timestamp.fromDate(AppClock.realNow()));

      transaction.update(responseRef, {
        ResponseModel.dispatchNotesField: <dynamic>[
          if (existing is List) ...existing,
          entry,
        ],
      });
    });
  }

  @override
  Future<void> dispatchResponder({
    required String reportId,
    required String responderId,
    String? partnerId,
    String? dispatchNote,
    String? fromReportId,
  }) async {
    final newPartnerId = partnerId?.trim() ?? '';

    // Moving a responder off another report (see the interface). Empty = a
    // normal dispatch or same-report reassign.
    final fromId = fromReportId?.trim() ?? '';

    if (fromId.isNotEmpty && fromId == reportId) {
      return Future.error(
        const ReportAlreadyDispatchedException(
          'That responder is already assigned to this report.',
        ),
      );
    }

    // Trimmed and capped (the same cap firestore.rules enforce); blank = none.
    var noteText = dispatchNote?.trim() ?? '';
    if (noteText.length > DispatchNote.maxLength) {
      noteText = noteText.substring(0, DispatchNote.maxLength);
    }

    // The station's response id is deterministic: {reportID}_{serviceType},
    // or {reportID}_{serviceType}_{station} for a station forwarded to by
    // another station of its own department.
    final responseRef = await _ownResponseRef(reportId);
    final responderRef = _respondersCollection.doc(responderId);
    final fromResponseRef =
        fromId.isEmpty ? null : await _ownResponseRef(fromId);

    // One transaction: either the responder is locked AND the response is
    // accepted with that responder assigned (AND a previous responder is
    // freed on a reassign), or nothing changes. Two dispatchers picking the
    // same responder at the same time can't both succeed: the loser's
    // transaction re-runs, sees isAvailable == false, and throws
    // ResponderUnavailableException.
    return _firestore.runTransaction<void>((transaction) async {
      // All reads first, then writes.
      final responseSnap = await transaction.get(responseRef);
      final responderSnap = await transaction.get(responderRef);
      final fromSnap = fromResponseRef == null
          ? null
          : await transaction.get(fromResponseRef);

      final responseData = responseSnap.data();
      if (!responseSnap.exists || responseData == null) {
        throw StateError('This station has no response on report $reportId.');
      }

      if (agencyId.isEmpty ||
          _trimmedString(responseData['serviceID']) != agencyId) {
        throw StateError('Report $reportId is routed to another station.');
      }

      final status = responseData['status'] as String?;
      final previousId = ResponseModel.assigneeOf(responseData);

      // Reassign to another report: the responder must really be the primary
      // of the report they are being moved off, and still be movable.
      final fromData = fromSnap?.data();

      if (fromSnap != null) {
        if (!fromSnap.exists ||
            fromData == null ||
            _trimmedString(fromData['serviceID']) != agencyId ||
            ResponseModel.assigneeOf(fromData) != responderId) {
          throw const ResponderUnavailableException(
            'That responder is no longer assigned to the report they were '
            'on, so they cannot be moved.',
          );
        }

        if (ResponseModel.teamOf(fromData).isNotEmpty) {
          throw const ReportAlreadyDispatchedException(
            'That responder is leading a team on their current report, so '
            'they cannot be moved on their own.',
          );
        }

        const movable = <String?>{'accepted', 'dispatched'};

        if (!movable.contains(fromData['status'])) {
          throw const ReportAlreadyDispatchedException(
            'That responder is already on scene, or their report is '
            'resolved, so they cannot be moved to another report.',
          );
        }
      }

      // Partner of the assignment being left: they go along.
      final movingPartnerId =
          fromData == null ? '' : ResponseModel.partnerOf(fromData);

      if (previousId == responderId) {
        throw const ReportAlreadyDispatchedException(
          'That responder is already assigned to this report.',
        );
      }

      // Assignable from pending, or reassignable from accepted (a missing
      // status counts as pending). Once the responder is en route, on scene
      // or done, the assignment is theirs to progress.
      const assignable = <String?>{null, 'pending', 'accepted'};

      if (!assignable.contains(status)) {
        throw const ReportAlreadyDispatchedException(
          'This report is already dispatched, on scene or resolved, so its '
          'responder can no longer be changed.',
        );
      }

      // Read the previous responder (if any) before any write.
      final previousSnap = previousId.isEmpty
          ? null
          : await transaction.get(_respondersCollection.doc(previousId));

      // Buddy system: the partner being paired now, and the one paired by the
      // assignment being replaced (read before any write, like the rest).
      final previousPartnerId = ResponseModel.partnerOf(responseData);

      final partnerSnap = newPartnerId.isEmpty
          ? null
          : await transaction.get(_respondersCollection.doc(newPartnerId));

      final previousPartnerSnap =
          previousPartnerId.isEmpty || previousPartnerId == newPartnerId
              ? null
              : await transaction.get(
                  _respondersCollection.doc(previousPartnerId),
                );

      // Leftover crew from before vehicles were removed: nobody is added to a
      // crew any more, but anyone still locked to this report (or to the one
      // being left) by an old dispatch must be freed. Reads come before the
      // first write below.
      final previousCoIds = ResponseModel.coResponderIdsOf(responseData);
      final leftCoIds = fromData == null
          ? const <String>[]
          : ResponseModel.coResponderIdsOf(fromData);

      final staleSnaps = <DocumentSnapshot<Map<String, dynamic>>>[];

      for (final id in {...previousCoIds, ...leftCoIds}) {
        if (id == responderId || id == newPartnerId) continue;

        staleSnaps.add(await transaction.get(_respondersCollection.doc(id)));
      }

      final responderData = responderSnap.data();
      if (!responderSnap.exists || responderData == null) {
        throw const ResponderUnavailableException();
      }

      // Server-side re-check of everything the list filtered on.
      if (responderData['department'] != department.name) {
        throw const ResponderUnavailableException(
          'That responder belongs to a different department.',
        );
      }

      // Same station as the dispatcher. A responder with no station (created
      // before agencies existed) doesn't match, so they can't be dispatched
      // until the Super Admin gives them one.
      if (_stationOf(responderData) != agencyId) {
        throw const ResponderUnavailableException(
          'That responder belongs to a different agency.',
        );
      }

      // A partner is a non-login buddy profile: it can only be paired, never
      // dispatched as the primary (the picker never lists them; this guards a
      // hand-made call).
      if (responderData['isDummy'] == true ||
          responderData['accountType'] == ResponderModel.partnerAccountType) {
        throw const ResponderUnavailableException(
          'A partner officer cannot be dispatched on their own.',
        );
      }

      // No login = nobody can progress the response (en route, on scene,
      // done) or release the lock from the field. They can only go as crew.
      if (responderData['canLogin'] == false) {
        throw const ResponderUnavailableException(
          'That responder has no login, so they cannot lead a response.',
        );
      }

      if (responderData['isActive'] == false) {
        throw const ResponderUnavailableException(
          "That responder's account is inactive.",
        );
      }

      // Locked, but to THIS report as leftover crew of an old dispatch:
      // allowed, so they can be made the primary on a reassign.
      final lockedHereAsCrew = responderData[_currentReportField] == reportId &&
          previousCoIds.contains(responderId);

      // Locked to the report they are being moved off: that lock is what the
      // transaction replaces, so it is not "busy".
      final movingPrimary =
          fromId.isNotEmpty && responderData[_currentReportField] == fromId;

      // Off duty: not in rotation, so not sendable. (A crew member already on
      // THIS report may still be made the primary on a reassign.)
      if (responderData[_dutyField] == false && !lockedHereAsCrew) {
        throw const ResponderUnavailableException(
          'That responder is off duty.',
        );
      }

      if (responderData[_availabilityField] == false &&
          !lockedHereAsCrew &&
          !movingPrimary) {
        throw const ResponderUnavailableException();
      }

      // Server-side re-check of the partner, same posture as the responder.
      String partnerLabel = '';

      if (newPartnerId.isNotEmpty) {
        final partnerData = partnerSnap?.data();

        if (partnerSnap == null || !partnerSnap.exists || partnerData == null) {
          throw const PartnerUnavailableException();
        }

        if (newPartnerId == responderId) {
          throw const PartnerUnavailableException(
            'A responder cannot be their own partner.',
          );
        }

        final isPartnerProfile = partnerData['isDummy'] == true ||
            partnerData['accountType'] == ResponderModel.partnerAccountType;

        if (!isPartnerProfile) {
          throw const PartnerUnavailableException(
            'That officer is not a partner profile.',
          );
        }

        if (partnerData['department'] != department.name ||
            _stationOf(partnerData) != agencyId) {
          throw const PartnerUnavailableException(
            'That partner belongs to a different station.',
          );
        }

        if (partnerData['isActive'] == false) {
          throw const PartnerUnavailableException(
            "That partner's profile is inactive.",
          );
        }

        // The buddy of the assignment being left may come along.
        final partnerComesAlong = fromId.isNotEmpty &&
            newPartnerId == movingPartnerId &&
            partnerData[_currentReportField] == fromId;

        if (partnerData[_dutyField] == false &&
            partnerData[_currentReportField] != reportId &&
            !partnerComesAlong) {
          throw const PartnerUnavailableException(
            'That partner is off duty.',
          );
        }

        // Free, or already locked to THIS report (re-pairing the same buddy
        // while the primary is reassigned).
        if (partnerData[_availabilityField] == false &&
            partnerData[_currentReportField] != reportId &&
            !partnerComesAlong) {
          throw const PartnerUnavailableException();
        }

        final rank = _trimmedString(partnerData['rank']);
        final name = _trimmedString(partnerData['fullName']);
        partnerLabel = rank.isEmpty ? name : '$rank $name';

        transaction.update(partnerSnap.reference, {
          _availabilityField: false,
          _currentReportField: reportId,
        });
      }

      // Reassign: free the previous partner, but only if they are still
      // locked to THIS report and are not the partner being kept.
      final previousPartnerData = previousPartnerSnap?.data();
      if (previousPartnerSnap != null &&
          previousPartnerSnap.exists &&
          previousPartnerData != null &&
          previousPartnerData[_currentReportField] == reportId) {
        transaction.update(previousPartnerSnap.reference, {
          _availabilityField: true,
          _currentReportField: FieldValue.delete(),
        });
      }

      transaction.update(responderRef, {
        _availabilityField: false,
        _currentReportField: reportId,
      });

      // Reassign: free the previous responder, but only if they are still
      // locked to THIS report (never unlock someone sent elsewhere since).
      final previousData = previousSnap?.data();
      if (previousSnap != null &&
          previousSnap.exists &&
          previousData != null &&
          previousData[_currentReportField] == reportId) {
        transaction.update(previousSnap.reference, {
          _availabilityField: true,
          _currentReportField: FieldValue.delete(),
        });
      }

      // Free leftover crew, but only if they are still locked to one of the
      // two reports this transaction releases.
      for (final snap in staleSnaps) {
        final lockedTo = snap.data()?[_currentReportField];

        if (snap.exists &&
            (lockedTo == reportId || (fromId.isNotEmpty && lockedTo == fromId))) {
          transaction.update(snap.reference, {
            _availabilityField: true,
            _currentReportField: FieldValue.delete(),
          });
        }
      }

      // Only the keys a dispatcher may write on a response (firestore.rules).
      // The name is stored with the id so every screen and notification can
      // show it without a lookup; it is dropped when the responder has none.
      final responderName = _trimmedString(responderData['fullName']);

      // Dispatch notes are append-only: read the current list from the
      // response this transaction already holds and add one entry. (No
      // arrayUnion: a server timestamp is not allowed inside an array, and
      // the rules check that exactly one new entry was added.)
      final existingNotes = responseData[ResponseModel.dispatchNotesField];
      final dispatchNotes = <dynamic>[
        if (existingNotes is List) ...existingNotes,
        if (noteText.isNotEmpty)
          DispatchNote(
            authorID: dispatcherId,
            authorName: dispatcherName,
            responderID: responderId,
            responderName: responderName,
            text: noteText,
          ).toMap(Timestamp.fromDate(AppClock.realNow())),
      ];

      // Reassign to another report: the report being left is put ON HOLD
      // (the higher-priority report took precedence). It keeps its responder,
      // so the mobile app shows it as parked and the dispatcher can Resume it
      // when they are free; the stage it was in is saved in statusBeforeHold.
      // The partner travels with the responder. One note records why. Keys
      // are the ones firestore.rules let a dispatcher write.
      if (fromResponseRef != null && fromData != null) {
        final leftNotes = fromData[ResponseModel.dispatchNotesField];

        transaction.update(fromResponseRef, {
          ResponseModel.dispatchNotesField: <dynamic>[
            if (leftNotes is List) ...leftNotes,
            DispatchNote(
              authorID: dispatcherId,
              authorName: dispatcherName,
              responderID: responderId,
              responderName: responderName,
              text: 'Put on hold: the responder was sent to a '
                  'higher-priority incident.',
            ).toMap(Timestamp.fromDate(AppClock.realNow())),
          ],
          ResponseModel.partnerIdField: FieldValue.delete(),
          ResponseModel.partnerNameField: FieldValue.delete(),
          ResponseModel.coResponderIdsField: FieldValue.delete(),
          ResponseModel.coRespondersField: FieldValue.delete(),
          'status': ReportStatus.held.name,
          'statusBeforeHold': fromData['status'],
          'heldAt': FieldValue.serverTimestamp(),
        });
      }

      transaction.update(responseRef, {
        // Only touched when there is a new note, so a plain reassign leaves
        // the field exactly as it was.
        if (noteText.isNotEmpty) ResponseModel.dispatchNotesField: dispatchNotes,
        ResponseModel.responderIdField: responderId,
        // A single responder is not a team: this also takes a team off the
        // case when the dispatcher swaps a team for one responder.
        ResponseModel.teamIdField: null,
        ResponseModel.responderNameField:
            responderName.isEmpty ? FieldValue.delete() : responderName,
        // Written (or cleared, on a solo reassign) together with the primary.
        ResponseModel.partnerIdField:
            newPartnerId.isEmpty ? FieldValue.delete() : newPartnerId,
        ResponseModel.partnerNameField:
            partnerLabel.isEmpty ? FieldValue.delete() : partnerLabel,
        // Clears any leftover crew from an old dispatch.
        ResponseModel.coResponderIdsField: FieldValue.delete(),
        ResponseModel.coRespondersField: FieldValue.delete(),
        'status': ReportStatus.accepted.name,
        'acceptedAt': FieldValue.serverTimestamp(),
      });
    });
  }

  @override
  Future<void> dispatchTeam({
    required String reportId,
    required String teamId,
    String? dispatchNote,
  }) async {
    var noteText = dispatchNote?.trim() ?? '';
    if (noteText.length > DispatchNote.maxLength) {
      noteText = noteText.substring(0, DispatchNote.maxLength);
    }

    final responseRef = await _ownResponseRef(reportId);
    final teamRef = _firestore.collection('teams').doc(teamId);

    // One transaction: the response is updated ONCE with the team's leader as
    // `assignedTo` and the team as `teamID`. Nobody's `isAvailable` is
    // written: the onResponseAssigned Cloud Function marks the whole team
    // busy (and frees them again, per member, when the case resolves).
    return _firestore.runTransaction<void>((transaction) async {
      // ---- reads (all before any write) ----
      final responseSnap = await transaction.get(responseRef);
      final teamSnap = await transaction.get(teamRef);

      final responseData = responseSnap.data();
      if (!responseSnap.exists || responseData == null) {
        throw StateError('This station has no response on report $reportId.');
      }

      if (agencyId.isEmpty ||
          _trimmedString(responseData['serviceID']) != agencyId) {
        throw StateError('Report $reportId is routed to another station.');
      }

      final teamData = teamSnap.data();
      if (!teamSnap.exists || teamData == null) {
        throw const TeamUnavailableException(
          'That team no longer exists.',
        );
      }

      if (teamData['department'] != department.name ||
          _trimmedString(teamData['serviceID']) != agencyId) {
        throw const TeamUnavailableException(
          'That team belongs to a different station.',
        );
      }

      final members = ((teamData['memberIDs'] as List?) ?? const [])
          .whereType<String>()
          .toList();
      final leaderId = _trimmedString(teamData['teamLeaderID']);

      // The leader owns the case, so a team without one cannot be sent.
      if (leaderId.isEmpty || !members.contains(leaderId)) {
        throw const TeamUnavailableException(
          'That team has no leader. Name a leader in the team roster first.',
        );
      }

      final leaderSnap =
          await transaction.get(_respondersCollection.doc(leaderId));

      final status = responseData['status'] as String?;
      final previousId = ResponseModel.assigneeOf(responseData);
      final previousTeamId = ResponseModel.teamOf(responseData);

      if (previousId == leaderId && previousTeamId == teamId) {
        throw const ReportAlreadyDispatchedException(
          'That team is already assigned to this report.',
        );
      }

      const assignable = <String?>{null, 'pending', 'accepted'};

      if (!assignable.contains(status)) {
        throw const ReportAlreadyDispatchedException(
          'This report is already dispatched, on scene or resolved, so its '
          'responder can no longer be changed.',
        );
      }

      // What the assignment being replaced leaves behind. Teams and members
      // are freed by the Cloud Function; a police partner and old vehicle
      // crew are not its business, so they are freed here (read first).
      final previousSnap = previousId.isEmpty || previousId == leaderId
          ? null
          : await transaction.get(_respondersCollection.doc(previousId));

      final previousPartnerId = ResponseModel.partnerOf(responseData);
      final previousPartnerSnap = previousPartnerId.isEmpty
          ? null
          : await transaction.get(_respondersCollection.doc(previousPartnerId));

      final staleSnaps = <DocumentSnapshot<Map<String, dynamic>>>[];

      for (final id in ResponseModel.coResponderIdsOf(responseData)) {
        if (id == leaderId || members.contains(id)) continue;

        staleSnaps.add(await transaction.get(_respondersCollection.doc(id)));
      }

      // ---- checks on the leader (same posture as a single dispatch) ----
      final leader = leaderSnap.data();

      if (!leaderSnap.exists || leader == null) {
        throw const TeamUnavailableException(
          "That team's leader no longer exists.",
        );
      }

      if (leader['department'] != department.name ||
          _stationOf(leader) != agencyId) {
        throw const TeamUnavailableException(
          "That team's leader belongs to a different station.",
        );
      }

      if (leader['isDummy'] == true ||
          leader['accountType'] == ResponderModel.partnerAccountType ||
          leader['canLogin'] == false) {
        throw const TeamUnavailableException(
          "That team's leader has no login, so they cannot lead a response.",
        );
      }

      if (leader['isActive'] == false) {
        throw const TeamUnavailableException(
          "That team's leader account is inactive.",
        );
      }

      if (leader[_dutyField] == false) {
        throw const TeamUnavailableException(
          "That team's leader is off duty.",
        );
      }

      // Busy on another case. (The leader being on THIS report as a single
      // responder is fine: the dispatcher is upgrading it to the full team.)
      final alreadyHere = previousId == leaderId &&
          leader[_currentReportField] == reportId;

      if (leader[_availabilityField] == false && !alreadyHere) {
        throw const TeamUnavailableException(
          "That team's leader is already on another report.",
        );
      }

      // ---- writes ----
      // Not the leader's own isAvailable (see above). Only housekeeping for
      // whoever the replaced assignment locked and the function doesn't know.
      final previousData = previousSnap?.data();
      if (previousSnap != null &&
          previousSnap.exists &&
          previousData != null &&
          previousData[_currentReportField] == reportId) {
        // The pointer only: availability is the function's job.
        transaction.update(previousSnap.reference, {
          _currentReportField: FieldValue.delete(),
        });
      }

      final previousPartnerData = previousPartnerSnap?.data();
      if (previousPartnerSnap != null &&
          previousPartnerSnap.exists &&
          previousPartnerData != null &&
          previousPartnerData[_currentReportField] == reportId) {
        transaction.update(previousPartnerSnap.reference, {
          _availabilityField: true,
          _currentReportField: FieldValue.delete(),
        });
      }

      for (final snap in staleSnaps) {
        if (snap.exists && snap.data()?[_currentReportField] == reportId) {
          transaction.update(snap.reference, {
            _availabilityField: true,
            _currentReportField: FieldValue.delete(),
          });
        }
      }

      final leaderName = _trimmedString(leader['fullName']);

      final existingNotes = responseData[ResponseModel.dispatchNotesField];
      final dispatchNotes = <dynamic>[
        if (existingNotes is List) ...existingNotes,
        if (noteText.isNotEmpty)
          DispatchNote(
            authorID: dispatcherId,
            authorName: dispatcherName,
            responderID: leaderId,
            responderName: leaderName,
            text: noteText,
          ).toMap(Timestamp.fromDate(AppClock.realNow())),
      ];

      // The one update: assignedTo = the team leader, teamID = the team.
      // participantIDs, subLeaderID and the two switches are NOT written.
      transaction.update(responseRef, {
        if (noteText.isNotEmpty) ResponseModel.dispatchNotesField: dispatchNotes,
        ResponseModel.responderIdField: leaderId,
        ResponseModel.teamIdField: teamId,
        ResponseModel.responderNameField:
            leaderName.isEmpty ? FieldValue.delete() : leaderName,
        // A team replaces any buddy / old crew.
        ResponseModel.partnerIdField: FieldValue.delete(),
        ResponseModel.partnerNameField: FieldValue.delete(),
        ResponseModel.coResponderIdsField: FieldValue.delete(),
        ResponseModel.coRespondersField: FieldValue.delete(),
        'status': ReportStatus.accepted.name,
        'acceptedAt': FieldValue.serverTimestamp(),
      });
    });
  }
}
