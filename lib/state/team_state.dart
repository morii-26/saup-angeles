import '../models/team_model.dart';

class TeamState {
  final List<TeamModel> teams;

  /// True until the first snapshot arrives.
  final bool isLoading;

  /// A team write is running; dialogs disable their buttons meanwhile.
  final bool isBusy;

  /// Set when the live list itself failed (not a failed write).
  final String? loadError;

  const TeamState({
    this.teams = const [],
    this.isLoading = false,
    this.isBusy = false,
    this.loadError,
  });

  TeamState copyWith({
    List<TeamModel>? teams,
    bool? isLoading,
    bool? isBusy,
    Object? loadError = _noChange,
  }) {
    return TeamState(
      teams: teams ?? this.teams,
      isLoading: isLoading ?? this.isLoading,
      isBusy: isBusy ?? this.isBusy,
      loadError: identical(loadError, _noChange)
          ? this.loadError
          : loadError as String?,
    );
  }
}

const _noChange = Object();
