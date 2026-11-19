import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/foundation.dart';

import '/enum/emergency_type.dart';
import '/models/responder_credentials.dart';
import '/models/responder_model.dart';
import 'dispatch_repository.dart';

class FirestoreDispatchRepository implements DispatchRepository {
  final FirebaseFirestore _firestore;
  final EmergencyType department;
  final FirebaseFunctions _functions;

  /// The signed-in dispatcher's station. A dispatcher may only change
  /// responders of this station. Empty only for dispatchers created before
  /// stations existed; those fall back to department-wide, like dispatching.
  final String agencyId;

  FirestoreDispatchRepository({
    required this.department,
    this.agencyId = '',
    FirebaseFirestore? firestore,
    FirebaseFunctions? functions,
  }) : _firestore = firestore ?? FirebaseFirestore.instance,
       _functions = functions ?? FirebaseFunctions.instance;

  CollectionReference<Map<String, dynamic>> get _responders =>
      _firestore.collection('responders');

  @override
  Future<List<ResponderModel>> getResponders() async {
    final snapshot = await _responders
        .where('department', isEqualTo: department.name)
        .get();

    return snapshot.docs
        .map((doc) => ResponderModel.fromMap(doc.data(), doc.id))
        .toList();
  }

  @override
  Stream<List<ResponderModel>> watchResponders() {
    return _responders
        .where('department', isEqualTo: department.name)
        .snapshots()
        .map((snapshot) {
      final responders = <ResponderModel>[];

      for (final doc in snapshot.docs) {
        try {
          responders.add(ResponderModel.fromMap(doc.data(), doc.id));
        } catch (e) {
          // One malformed document must not blank the whole table.
          debugPrint('[RESPONDERS] Skipped ${doc.id}: $e');
        }
      }

      return responders;
    });
  }

  @override
  Future<void> setResponderDuty(
    String id, {
    required bool isOnDuty,
  }) async {
    final ref = _responders.doc(id);

    await _firestore.runTransaction((tx) async {
      final snapshot = await tx.get(ref);
      final data = snapshot.data();

      if (!snapshot.exists || data == null) {
        throw const AvailabilityChangeException(
          'This responder no longer exists.',
        );
      }

      // Only this dispatcher's own people. (firestore.rules let any signed-in
      // user write `responders`, so this check is what keeps a dispatcher
      // from another department or station from flipping them.)
      if (data['department'] != department.name) {
        throw const AvailabilityChangeException(
          'You can only change responders of your own department.',
        );
      }

      final serviceId = ((data['serviceID'] as String?)?.trim().isNotEmpty ==
              true)
          ? (data['serviceID'] as String).trim()
          : ((data['assignedAgencyID'] as String?) ?? '').trim();

      if (agencyId.isNotEmpty && serviceId != agencyId) {
        throw const AvailabilityChangeException(
          'You can only change responders of your own station.',
        );
      }

      if (data['isActive'] == false) {
        throw const AvailabilityChangeException(
          'This account is inactive. Activate it first.',
        );
      }

      // The dispatch flow owns the lock while an incident is open. Flipping it
      // here would let the same responder be sent to a second report, or keep
      // them locked after the response ends.
      final onIncident = ((data['currentReportID'] as String?) ?? '').isNotEmpty;

      if (onIncident) {
        throw const AvailabilityChangeException(
          'This responder is on an incident. They become available again '
          'when the response ends.',
        );
      }

      // Nothing to do (the other dispatcher already changed it). A legacy
      // switch-off (isAvailable: false, no incident) still needs the repair
      // below when switching on.
      final dutyNow = data['isOnDuty'] != false;
      final lockFree = data['isAvailable'] != false;

      if (dutyNow == isOnDuty && (!isOnDuty || lockFree)) return;

      tx.update(ref, {
        'isOnDuty': isOnDuty,
        // No incident here (checked above), so the lock is safe to free. This
        // repairs responders switched off before isOnDuty existed, who were
        // stored as isAvailable: false.
        if (isOnDuty) 'isAvailable': true,
      });
    });
  }

  @override
  Future<ResponderCredentials?> addResponder(
    ResponderModel responder, {
    String? temporaryPassword,
  }) async {
    final callable = _functions.httpsCallable('createResponder');

    // Let FirebaseFunctionsException propagate unchanged — DispatchViewModel
    // and the View need the real .code (already-exists, permission-denied,
    // etc.), not a generic Exception that's lost that information.
    final result = await callable.call({
      'fullName': responder.fullName,
      'email': responder.email,
      'contactNumber': responder.contactNumber,
      'role': responder.role.name,
      'isTeamLeader': responder.isTeamLeader,
      // false = profile only: the function skips the Auth user and the
      // credentials email. Sent as an explicit boolean either way.
      'canLogin': responder.canLogin,
      if (responder.canLogin &&
          temporaryPassword != null &&
          temporaryPassword.isNotEmpty)
        'temporaryPassword': temporaryPassword,
    });

    final data = Map<String, dynamic>.from(result.data as Map);

    // Nothing to hand over: there is no sign-in.
    if (!responder.canLogin) return null;

    return ResponderCredentials(
      responderCode: data['responderCode'] as String? ?? '',
      email: responder.email,
      temporaryPassword: data['temporaryPassword'] as String,
      emailSent: data['emailSent'] == true,
    );
  }

  @override
  Future<String> addPartnerOfficer(ResponderModel partner) async {
    final callable = _functions.httpsCallable('createPartnerOfficer');

    // Same convention as addResponder: FirebaseFunctionsException propagates
    // unchanged so the form can switch on .code.
    final result = await callable.call({
      'fullName': partner.fullName,
      'badgeNumber': partner.badgeNumber,
      'rank': partner.rank,
      'unit': partner.unit,
      'contactNumber': partner.contactNumber,
    });

    final data = Map<String, dynamic>.from(result.data as Map);

    return data['partnerId'] as String? ?? '';
  }

  @override
  Future<void> updateResponder(ResponderModel responder) async {
    final ref = _responders.doc(responder.id);

    final update = {
      ...responder.toMap(),
      'department': department.name,
    };

    // The usual case: nothing about team leadership can be affected.
    if (responder.isPartner || responder.isTeamLeader) {
      await ref.update(update);

      return;
    }

    // The Team Leader switch is off. If this responder currently leads a
    // team, clear that team's leader in the same write so a team never keeps
    // a leader who is no longer designated one.
    await _firestore.runTransaction((tx) async {
      final data = (await tx.get(ref)).data();
      final teamId = (data?['teamID'] as String?) ?? '';

      DocumentReference<Map<String, dynamic>>? teamRef;
      DocumentSnapshot<Map<String, dynamic>>? teamSnap;

      if (teamId.isNotEmpty) {
        teamRef = _firestore.collection('teams').doc(teamId);
        teamSnap = await tx.get(teamRef);
      }

      tx.update(ref, update);

      if (teamRef != null &&
          teamSnap != null &&
          teamSnap.exists &&
          teamSnap.data()?['teamLeaderID'] == responder.id) {
        tx.update(teamRef, {
          'teamLeaderID': '',
          'updatedAt': FieldValue.serverTimestamp(),
        });
      }
    });
  }

  // A response is "open" until it is resolved.
  static const _openStatuses = {'accepted', 'dispatched', 'onScene', 'held'};

  String _stationOf(Map<String, dynamic> data) {
    final service = (data['serviceID'] as String?)?.trim() ?? '';

    if (service.isNotEmpty) return service;

    return ((data['assignedAgencyID'] as String?) ?? '').trim();
  }

  @override
  Future<DeactivationBlock?> checkDeactivation(String id) async {
    final doc = await _responders.doc(id).get();
    final data = doc.data();

    if (!doc.exists || data == null) return null; // nothing left to protect

    final isPartner = data['accountType'] == 'partner' || data['isDummy'] == true;

    // A non-loginable responder never staffs a station on their own either:
    // nobody could take their incident in the field.
    final isNonLoginable = !isPartner && data['canLogin'] == false;

    // 1. Handling an emergency. The dispatch lock is the fast signal; the
    // responses are the source of truth, so a lock that went stale (or a
    // response assigned without it) still blocks.
    if (((data['currentReportID'] as String?) ?? '').isNotEmpty) {
      return DeactivationBlock.onIncident;
    }

    if (agencyId.isNotEmpty) {
      // serviceID in the query is what firestore.rules need to allow the read.
      final base = _firestore
          .collection('responses')
          .where('serviceID', isEqualTo: agencyId);

      final assigned = await base.where('assignedTo', isEqualTo: id).get();
      final paired = isPartner
          ? await base.where('assignedPartnerID', isEqualTo: id).get()
          : null;

      final all = [...assigned.docs, ...?paired?.docs];

      if (all.any((r) => _openStatuses.contains(r.data()['status']))) {
        return DeactivationBlock.onIncident;
      }
    }

    // 2. The only active responder left. Partners are paired with a responder
    // and never staff a station on their own, so they are not counted.
    if (!isPartner && !isNonLoginable && data['isActive'] != false) {
      final active = await _responders
          .where('department', isEqualTo: department.name)
          .where('isActive', isEqualTo: true)
          .get();

      final others = active.docs.where((d) {
        final other = d.data();
        final otherIsPartner =
            other['accountType'] == 'partner' || other['isDummy'] == true;

        return d.id != id &&
            !otherIsPartner &&
            other['canLogin'] != false &&
            (agencyId.isEmpty || _stationOf(other) == agencyId);
      });

      if (others.isEmpty) return DeactivationBlock.soleActiveResponder;
    }

    return null;
  }

  @override
  Future<void> deactivateResponder(String id) async {
    final block = await checkDeactivation(id);

    if (block != null) throw DeactivationBlockedException(block);

    final ref = _responders.doc(id);

    // The check above can be a moment old: re-read the lock inside the write so
    // a dispatch that lands in between still wins.
    await _firestore.runTransaction((tx) async {
      final data = (await tx.get(ref)).data();

      if (((data?['currentReportID'] as String?) ?? '').isNotEmpty) {
        throw const DeactivationBlockedException(DeactivationBlock.onIncident);
      }

      tx.update(ref, {
        'isActive': false,
        'isAvailable': false,
      });
    });
  }

  @override
  Future<void> activateResponder(String id) async {
    final ref = _responders.doc(id);

    // Re-activating someone who is still on an incident (deactivated while
    // dispatched) must not make them available: that would allow a second
    // dispatch. Their lock is released when the response ends.
    await _firestore.runTransaction((tx) async {
      final data = (await tx.get(ref)).data();
      final onIncident =
          ((data?['currentReportID'] as String?) ?? '').isNotEmpty;

      tx.update(ref, {
        'isActive': true,
        'isAvailable': !onIncident,
      });
    });
  }
}