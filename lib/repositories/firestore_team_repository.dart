import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';

import '/enum/emergency_type.dart';
import '/models/team_model.dart';
import 'team_repository.dart';

class FirestoreTeamRepository implements TeamRepository {
  final FirebaseFirestore _firestore;
  final FirebaseAuth _auth;

  @override
  final EmergencyType department;

  /// The signed-in dispatcher's station. Empty only for dispatchers created
  /// before stations existed; those fall back to department-wide, like the
  /// responder table.
  final String agencyId;

  FirestoreTeamRepository({
    required this.department,
    this.agencyId = '',
    FirebaseFirestore? firestore,
    FirebaseAuth? auth,
  }) : _firestore = firestore ?? FirebaseFirestore.instance,
       _auth = auth ?? FirebaseAuth.instance;

  CollectionReference<Map<String, dynamic>> get _teams =>
      _firestore.collection('teams');

  CollectionReference<Map<String, dynamic>> get _responders =>
      _firestore.collection('responders');

  //--------------------------------------------------------------------------
  // SCOPE CHECKS (firestore.rules enforce the same on the server)
  //--------------------------------------------------------------------------

  void _requireTeamInScope(Map<String, dynamic>? data) {
    if (data == null) {
      throw const TeamChangeException('This team no longer exists.');
    }

    if (data['department'] != department.name) {
      throw const TeamChangeException(
        'You can only manage teams of your own department.',
      );
    }

    final station = ((data['serviceID'] as String?) ?? '').trim();

    if (agencyId.isNotEmpty && station != agencyId) {
      throw const TeamChangeException(
        'You can only manage teams of your own station.',
      );
    }
  }

  String _responderStation(Map<String, dynamic> data) {
    final service = (data['serviceID'] as String?)?.trim() ?? '';

    if (service.isNotEmpty) return service;

    return ((data['assignedAgencyID'] as String?) ?? '').trim();
  }

  void _requireResponderInScope(
    Map<String, dynamic>? data, {
    required bool requireActive,
  }) {
    if (data == null) {
      throw const TeamChangeException('This responder no longer exists.');
    }

    if (data['department'] != department.name) {
      throw const TeamChangeException(
        'You can only manage responders of your own department.',
      );
    }

    if (agencyId.isNotEmpty && _responderStation(data) != agencyId) {
      throw const TeamChangeException(
        'You can only manage responders of your own station.',
      );
    }

    if (data['accountType'] == 'partner' || data['isDummy'] == true) {
      throw const TeamChangeException(
        'Partner officers cannot join a team.',
      );
    }

    if (requireActive && data['isActive'] == false) {
      throw const TeamChangeException(
        'This account is inactive. Activate it first.',
      );
    }
  }

  //--------------------------------------------------------------------------
  // WATCH
  //--------------------------------------------------------------------------

  @override
  Stream<List<TeamModel>> watchTeams() {
    Query<Map<String, dynamic>> query =
        _teams.where('department', isEqualTo: department.name);

    // Equality filters only, so no composite index is needed.
    if (agencyId.isNotEmpty) {
      query = query.where('serviceID', isEqualTo: agencyId);
    }

    return query.snapshots().map((snapshot) {
      final teams = <TeamModel>[];

      for (final doc in snapshot.docs) {
        try {
          teams.add(TeamModel.fromMap(doc.data(), doc.id));
        } catch (e) {
          // One malformed document must not blank the whole list.
          debugPrint('[TEAMS] Skipped ${doc.id}: $e');
        }
      }

      teams.sort(
        (a, b) => a.teamName.toLowerCase().compareTo(b.teamName.toLowerCase()),
      );

      return teams;
    });
  }

  //--------------------------------------------------------------------------
  // CREATE / RENAME / DELETE
  //--------------------------------------------------------------------------

  @override
  Future<String> createTeam(String teamName) async {
    final ref = _teams.doc();

    await ref.set({
      'teamName': teamName,
      'department': department.name,
      'serviceID': agencyId,
      'teamLeaderID': '',
      'subLeaderID': '',
      'memberIDs': <String>[],
      'createdBy': _auth.currentUser?.uid ?? '',
      'createdAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
    });

    return ref.id;
  }

  @override
  Future<void> renameTeam(String teamId, String teamName) async {
    final ref = _teams.doc(teamId);

    await _firestore.runTransaction((tx) async {
      final snapshot = await tx.get(ref);

      _requireTeamInScope(snapshot.data());

      tx.update(ref, {
        'teamName': teamName,
        'updatedAt': FieldValue.serverTimestamp(),
      });
    });
  }

  @override
  Future<void> deleteTeam(String teamId) async {
    final ref = _teams.doc(teamId);

    await _firestore.runTransaction((tx) async {
      final snapshot = await tx.get(ref);

      // Already gone (another dispatcher deleted it): nothing to do.
      if (!snapshot.exists) return;

      final data = snapshot.data();

      _requireTeamInScope(data);

      final memberIds = ((data?['memberIDs'] as List?) ?? const [])
          .whereType<String>()
          .toList();

      // All reads before any write.
      final members = <DocumentSnapshot<Map<String, dynamic>>>[];

      for (final id in memberIds) {
        members.add(await tx.get(_responders.doc(id)));
      }

      for (final member in members) {
        // Only free members who still point at THIS team.
        if (member.exists && member.data()?['teamID'] == teamId) {
          tx.update(member.reference, {'teamID': ''});
        }
      }

      tx.delete(ref);
    });
  }

  //--------------------------------------------------------------------------
  // MEMBERS
  //--------------------------------------------------------------------------

  @override
  Future<void> assignResponder(
    String responderId, {
    required String? teamId,
  }) async {
    final responderRef = _responders.doc(responderId);
    final targetId = teamId ?? '';

    await _firestore.runTransaction((tx) async {
      // ---- reads ----
      final responderSnap = await tx.get(responderRef);
      final responder = responderSnap.data();

      // Adding needs an active account; taking someone out never does.
      _requireResponderInScope(responder, requireActive: targetId.isNotEmpty);

      final currentId = (responder?['teamID'] as String?) ?? '';

      // Already where they should be.
      if (currentId == targetId) return;

      DocumentSnapshot<Map<String, dynamic>>? oldSnap;

      if (currentId.isNotEmpty) {
        oldSnap = await tx.get(_teams.doc(currentId));
      }

      DocumentSnapshot<Map<String, dynamic>>? newSnap;

      if (targetId.isNotEmpty) {
        newSnap = await tx.get(_teams.doc(targetId));

        _requireTeamInScope(newSnap.data());
      }

      // ---- writes ----
      if (oldSnap != null && oldSnap.exists) {
        tx.update(oldSnap.reference, {
          'memberIDs': FieldValue.arrayRemove([responderId]),
          // Leaving a team ends leading it, and ends being its sub leader.
          if (oldSnap.data()?['teamLeaderID'] == responderId)
            'teamLeaderID': '',
          if (oldSnap.data()?['subLeaderID'] == responderId)
            'subLeaderID': '',
          'updatedAt': FieldValue.serverTimestamp(),
        });
      }

      if (newSnap != null) {
        tx.update(newSnap.reference, {
          'memberIDs': FieldValue.arrayUnion([responderId]),
          'updatedAt': FieldValue.serverTimestamp(),
        });
      }

      tx.update(responderRef, {'teamID': targetId});
    });
  }

  @override
  Future<void> setTeamLeader(
    String teamId, {
    required String? responderId,
  }) async {
    final teamRef = _teams.doc(teamId);

    await _firestore.runTransaction((tx) async {
      final teamSnap = await tx.get(teamRef);
      final team = teamSnap.data();

      _requireTeamInScope(team);

      if (responderId != null) {
        final members = ((team?['memberIDs'] as List?) ?? const [])
            .whereType<String>();

        if (!members.contains(responderId)) {
          throw const TeamChangeException(
            'Add this responder to the team before naming them leader.',
          );
        }

        final responder = (await tx.get(_responders.doc(responderId))).data();

        _requireResponderInScope(responder, requireActive: true);

        if (responder?['isTeamLeader'] != true) {
          throw const TeamChangeException(
            'Only a responder marked as Team Leader can lead a team. Edit '
            'the responder to turn it on.',
          );
        }
      }

      tx.update(teamRef, {
        'teamLeaderID': responderId ?? '',
        // The sub leader can never be the leader: promoting the sub leader
        // frees that seat.
        if (responderId != null && team?['subLeaderID'] == responderId)
          'subLeaderID': '',
        'updatedAt': FieldValue.serverTimestamp(),
      });
    });
  }

  @override
  Future<void> setSubLeader(
    String teamId, {
    required String? responderId,
  }) async {
    final teamRef = _teams.doc(teamId);

    await _firestore.runTransaction((tx) async {
      final teamSnap = await tx.get(teamRef);
      final team = teamSnap.data();

      _requireTeamInScope(team);

      if (responderId != null) {
        final members = ((team?['memberIDs'] as List?) ?? const [])
            .whereType<String>();

        // Validate on save: a member of THIS team...
        if (!members.contains(responderId)) {
          throw const TeamChangeException(
            'The sub leader must be a member of this team.',
          );
        }

        // ...who is not the team leader.
        if (team?['teamLeaderID'] == responderId) {
          throw const TeamChangeException(
            'The team leader cannot also be the sub leader.',
          );
        }

        final responder = (await tx.get(_responders.doc(responderId))).data();

        _requireResponderInScope(responder, requireActive: true);
      }

      tx.update(teamRef, {
        // Empty string = no sub leader.
        'subLeaderID': responderId ?? '',
        'updatedAt': FieldValue.serverTimestamp(),
      });
    });
  }
}
