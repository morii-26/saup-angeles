import 'package:cloud_firestore/cloud_firestore.dart';
import '/services/clock/app_clock.dart';

import '/enum/emergency_type.dart';

/// `teams/{teamID}`: a group of responders from one station, with at most one
/// leader.
///
/// READ-ONLY on the client model. Teams are written only through
/// [TeamRepository], whose transactions keep `memberIDs` here in step with
/// `responders/{id}.teamID`. A responder belongs to at most one team.
class TeamModel {
  final String id;
  final String teamName;
  final EmergencyType department;

  /// The station (emergency service) that owns the team. Same field name
  /// firestore.rules use on responders and dispatchers. Empty only for
  /// dispatchers created before stations existed.
  final String serviceID;

  /// A member whose `isTeamLeader` designation is on. Empty = no leader yet.
  final String teamLeaderID;

  /// The team's sub leader: a member who can be handed parts of a case by the
  /// team leader on the mobile app. Empty (or absent) = no sub leader.
  ///
  /// Always a member and never the leader. The `teams` collection is the only
  /// place it is assigned; the mobile app never writes it. Each new
  /// assignment of the team to a case copies it onto the response.
  final String subLeaderID;

  /// Every member, the leader included.
  final List<String> memberIDs;

  final DateTime createdAt;

  const TeamModel({
    required this.id,
    required this.teamName,
    required this.department,
    required this.createdAt,
    this.serviceID = '',
    this.teamLeaderID = '',
    this.subLeaderID = '',
    this.memberIDs = const [],
  });

  int get memberCount => memberIDs.length;

  bool hasMember(String responderId) => memberIDs.contains(responderId);

  /// A leader only counts while they are still a member.
  bool get hasLeader =>
      teamLeaderID.isNotEmpty && memberIDs.contains(teamLeaderID);

  bool isLeader(String responderId) => hasLeader && teamLeaderID == responderId;

  /// A sub leader only counts while they are still a member and are not the
  /// leader (the same rule the repository enforces on save).
  bool get hasSubLeader =>
      subLeaderID.isNotEmpty &&
      memberIDs.contains(subLeaderID) &&
      subLeaderID != teamLeaderID;

  bool isSubLeader(String responderId) =>
      hasSubLeader && subLeaderID == responderId;

  /// A team can be assigned to a case only through its leader (the leader owns
  /// the case, shares location and controls the sub leader switches).
  bool get canBeAssigned => hasLeader;

  /// Throws [FormatException] for a document with an unknown department, so
  /// the caller can skip it instead of misfiling it.
  factory TeamModel.fromMap(Map<String, dynamic> map, String id) {
    final department = tryParseEmergencyType(map['department'] as String?);

    if (department == null) {
      throw FormatException('Team $id has an unknown department.');
    }

    return TeamModel(
      id: id,
      teamName: (map['teamName'] as String?)?.trim() ?? '',
      department: department,
      serviceID: (map['serviceID'] as String?)?.trim() ?? '',
      teamLeaderID: (map['teamLeaderID'] as String?)?.trim() ?? '',
      subLeaderID: (map['subLeaderID'] as String?)?.trim() ?? '',
      memberIDs: ((map['memberIDs'] as List?) ?? const [])
          .whereType<String>()
          .toList(),
      // Null while the server timestamp of a fresh write is still pending.
      createdAt: (map['createdAt'] as Timestamp?)?.toDate() ?? AppClock.now(),
    );
  }
}
