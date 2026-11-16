import '../models/responder_model.dart';
import '../enum/responder_role.dart';

/// Responder table filter: real accounts vs buddy-system partner profiles.
enum ResponderAccountFilter { primary, partner }

class DispatchState {
  final List<ResponderModel> responders;
  final bool isLoading;

  final String searchQuery;

  final ResponderRole? selectedRole;

  final bool? activeOnly;

  final ResponderAccountFilter? accountFilter;

  final int? sortColumnIndex;
  final bool sortAscending;

  final String? errorMessage;

  /// Responder ids whose availability switch is being written right now. The
  /// table disables just those switches, so one tap can never send two writes.
  final Set<String> availabilityBusy;

  const DispatchState({
    this.responders = const [],
    this.isLoading = false,
    this.searchQuery = '',
    this.selectedRole,
    this.activeOnly,
    this.accountFilter,
    this.sortColumnIndex,
    this.sortAscending = true,
    this.errorMessage,
    this.availabilityBusy = const {},
  });

  DispatchState copyWith({
    List<ResponderModel>? responders,
    bool? isLoading,
    String? searchQuery,
    Object? selectedRole = _noChange,
    Object? activeOnly = _noChange,
    Object? accountFilter = _noChange,
    int? sortColumnIndex,
    bool? sortAscending,
    Object? errorMessage = _noChange,
    Set<String>? availabilityBusy,
  }) {
    return DispatchState(
      responders: responders ?? this.responders,
      isLoading: isLoading ?? this.isLoading,
      searchQuery: searchQuery ?? this.searchQuery,
      selectedRole: identical(selectedRole, _noChange)
          ? this.selectedRole
          : selectedRole as ResponderRole?,
      activeOnly: identical(activeOnly, _noChange)
          ? this.activeOnly
          : activeOnly as bool?,
      accountFilter: identical(accountFilter, _noChange)
          ? this.accountFilter
          : accountFilter as ResponderAccountFilter?,
      sortColumnIndex: sortColumnIndex ?? this.sortColumnIndex,
      sortAscending: sortAscending ?? this.sortAscending,
      errorMessage: identical(errorMessage, _noChange)
          ? this.errorMessage
          : errorMessage as String?,
      availabilityBusy: availabilityBusy ?? this.availabilityBusy,
    );
  }
}

const _noChange = Object();