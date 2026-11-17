import '/enum/emergency_type.dart';
import '/models/team_model.dart';

/// Why a team change was refused. [message] is plain language for the
/// dispatcher.
class TeamChangeException implements Exception {
  final String message;

  const TeamChangeException(this.message);

  @override
  String toString() => message;
}

abstract class TeamRepository {
  EmergencyType get department;

  /// Live list of this dispatcher's teams (their department and station),
  /// sorted by name.
  Stream<List<TeamModel>> watchTeams();

  /// Creates an empty team in the dispatcher's department and station and
  /// returns its id.
  Future<String> createTeam(String teamName);

  Future<void> renameTeam(String teamId, String teamName);

  /// Deletes the team and frees every member (their `teamID` is cleared).
  Future<void> deleteTeam(String teamId);

  /// Puts a responder in [teamId], or takes them out of any team when it is
  /// null. A responder already in another team is moved: they are removed
  /// from the old team (and stop leading it) in the same transaction.
  Future<void> assignResponder(String responderId, {required String? teamId});

  /// Names [responderId] the leader of the team, or clears the leader when it
  /// is null. Only a member whose Team Leader designation is on can lead.
  ///
  /// Naming the current sub leader as leader clears the sub leader in the same
  /// write (the sub leader can never be the leader).
  Future<void> setTeamLeader(String teamId, {required String? responderId});

  /// Names [responderId] the sub leader of the team, or clears the sub leader
  /// when it is null (written as an empty string).
  ///
  /// Refused unless the responder is a member of the team and is not the
  /// team leader. A sub leader is assigned only here: the mobile app never
  /// writes it.
  Future<void> setSubLeader(String teamId, {required String? responderId});
}
