import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/models/team_model.dart';
import '/providers/team_repository_provider.dart';
import '/repositories/team_repository.dart';
import '/state/team_state.dart';

/// Team management for the Dispatcher Dashboard.
///
/// Every action returns null on success, or a plain-language message for the
/// dispatcher when it was refused or failed (same convention as
/// DispatchViewModel.setDuty), so dialogs can show it inline.
class TeamViewModel extends Notifier<TeamState> {
  TeamRepository? _repository;
  StreamSubscription<List<TeamModel>>? _subscription;
  bool _disposed = false;

  @override
  TeamState build() {
    _repository = ref.watch(teamRepositoryProvider);
    _disposed = false;

    ref.onDispose(() {
      _disposed = true;
      _subscription?.cancel();
      _subscription = null;
    });

    if (_repository != null) {
      Future.microtask(_listen);
    }

    return TeamState(isLoading: _repository != null);
  }

  void _listen() {
    final repository = _repository;

    if (repository == null || _subscription != null || _disposed) return;

    _subscription = repository.watchTeams().listen(
      (teams) {
        state = state.copyWith(
          teams: teams,
          isLoading: false,
          loadError: null,
        );
      },
      onError: (Object error, StackTrace stack) {
        debugPrint('[TEAMS] live list failed: $error');

        state = state.copyWith(
          isLoading: false,
          loadError: 'Could not load teams. Check your connection.',
        );
      },
    );
  }

  //--------------------------------------------------------------------------
  // NAME RULES
  //--------------------------------------------------------------------------

  /// Collapses runs of spaces. The form and the server rules both use the
  /// trimmed result.
  static String normalizeName(String value) =>
      value.trim().replaceAll(RegExp(r'\s+'), ' ');

  static String? validateName(String? value) {
    final name = normalizeName(value ?? '');

    if (name.length < 2) return 'Enter a team name (at least 2 characters).';
    if (name.length > 50) return 'Team name must be 50 characters or fewer.';

    return null;
  }

  bool _nameTaken(String name, {String? exceptTeamId}) {
    final wanted = name.toLowerCase();

    return state.teams.any(
      (t) => t.id != exceptTeamId && t.teamName.toLowerCase() == wanted,
    );
  }

  //--------------------------------------------------------------------------
  // ACTIONS
  //--------------------------------------------------------------------------

  Future<String?> createTeam(String rawName) {
    final name = normalizeName(rawName);
    final invalid = validateName(name);

    if (invalid != null) return Future.value(invalid);

    if (_nameTaken(name)) {
      return Future.value('A team with this name already exists.');
    }

    return _run(
      (repo) => repo.createTeam(name),
      'Could not create the team. Please try again.',
    );
  }

  Future<String?> renameTeam(String teamId, String rawName) {
    final name = normalizeName(rawName);
    final invalid = validateName(name);

    if (invalid != null) return Future.value(invalid);

    if (_nameTaken(name, exceptTeamId: teamId)) {
      return Future.value('A team with this name already exists.');
    }

    return _run(
      (repo) => repo.renameTeam(teamId, name),
      'Could not rename the team. Please try again.',
    );
  }

  Future<String?> deleteTeam(String teamId) {
    return _run(
      (repo) => repo.deleteTeam(teamId),
      'Could not delete the team. Please try again.',
    );
  }

  /// [teamId] null = take the responder out of their team.
  Future<String?> assignResponder(String responderId, {String? teamId}) {
    return _run(
      (repo) => repo.assignResponder(responderId, teamId: teamId),
      'Could not update the team. Please try again.',
    );
  }

  /// [responderId] null = clear the team's leader.
  Future<String?> setTeamLeader(String teamId, String? responderId) {
    return _run(
      (repo) => repo.setTeamLeader(teamId, responderId: responderId),
      'Could not change the team leader. Please try again.',
    );
  }

  /// [responderId] null = clear the team's sub leader.
  Future<String?> setSubLeader(String teamId, String? responderId) {
    return _run(
      (repo) => repo.setSubLeader(teamId, responderId: responderId),
      'Could not change the sub leader. Please try again.',
    );
  }

  Future<String?> _run(
    Future<void> Function(TeamRepository repository) action,
    String failureMessage,
  ) async {
    final repository = _repository;

    if (repository == null) return 'No authenticated dispatcher.';

    if (state.isBusy) return 'Please wait for the current change to finish.';

    state = state.copyWith(isBusy: true);

    try {
      await action(repository);

      return null;
    } on TeamChangeException catch (e) {
      return e.message;
    } catch (e) {
      debugPrint('[TEAMS] write failed: $e');

      return failureMessage;
    } finally {
      // The dispatcher may have signed out while the write was in flight.
      if (!_disposed) state = state.copyWith(isBusy: false);
    }
  }
}
