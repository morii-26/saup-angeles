import '/models/active_assignment.dart';
import '/models/responder_model.dart';

// Sentinel so copyWith can tell "leave this nullable field alone" apart from
// "set it to null".
const Object _noChange = Object();

class ResponderAssignmentState {
  final List<ResponderModel> responders;
  final String searchQuery;
  final String? selectedResponderId;

  /// Police buddy system: the partner officers free to be paired, and the one
  /// the dispatcher picked (null = dispatch solo).
  final List<ResponderModel> partners;
  final String? selectedPartnerId;

  /// Assigning a whole team instead of one responder: the team the dispatcher
  /// picked (null = none). Mutually exclusive with [selectedResponderId].
  final String? selectedTeamId;

  /// Responders already working another report who can be moved to this one.
  final List<ActiveAssignment> assignments;

  /// "Dispatch Notes / Instructions" typed in the assign dialog. Saved on the
  /// response together with the assignment; blank = no note.
  final String dispatchNote;
  final bool isLoading;
  final bool isSubmitting;
  final String? errorMessage;

  /// Zero-based page of the (search-filtered) available responders.
  final int currentPage;
  final int pageSize;

  const ResponderAssignmentState({
    this.responders = const [],
    this.searchQuery = '',
    this.selectedResponderId,
    this.partners = const [],
    this.selectedPartnerId,
    this.selectedTeamId,
    this.assignments = const [],
    this.dispatchNote = '',
    this.isLoading = false,
    this.isSubmitting = false,
    this.errorMessage,
    this.currentPage = 0,
    this.pageSize = 10,
  });

  ResponderAssignmentState copyWith({
    List<ResponderModel>? responders,
    String? searchQuery,
    Object? selectedResponderId = _noChange,
    List<ResponderModel>? partners,
    Object? selectedPartnerId = _noChange,
    Object? selectedTeamId = _noChange,
    List<ActiveAssignment>? assignments,
    String? dispatchNote,
    bool? isLoading,
    bool? isSubmitting,
    Object? errorMessage = _noChange,
    int? currentPage,
    int? pageSize,
  }) {
    return ResponderAssignmentState(
      responders: responders ?? this.responders,
      searchQuery: searchQuery ?? this.searchQuery,
      selectedResponderId: identical(selectedResponderId, _noChange)
          ? this.selectedResponderId
          : selectedResponderId as String?,
      partners: partners ?? this.partners,
      selectedPartnerId: identical(selectedPartnerId, _noChange)
          ? this.selectedPartnerId
          : selectedPartnerId as String?,
      selectedTeamId: identical(selectedTeamId, _noChange)
          ? this.selectedTeamId
          : selectedTeamId as String?,
      assignments: assignments ?? this.assignments,
      dispatchNote: dispatchNote ?? this.dispatchNote,
      isLoading: isLoading ?? this.isLoading,
      isSubmitting: isSubmitting ?? this.isSubmitting,
      errorMessage: identical(errorMessage, _noChange)
          ? this.errorMessage
          : errorMessage as String?,
      currentPage: currentPage ?? this.currentPage,
      pageSize: pageSize ?? this.pageSize,
    );
  }
}