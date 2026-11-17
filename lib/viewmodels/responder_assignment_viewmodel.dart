import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/models/active_assignment.dart';
import '/models/responder_model.dart';
import '/providers/responder_assignment_repository_provider.dart';
import '/repositories/responder_assignment_repository.dart';
import '/state/responder_assignment_state.dart';

class ResponderAssignmentViewModel extends Notifier<ResponderAssignmentState> {
  ResponderAssignmentRepository? _repository;
  StreamSubscription<List<ResponderModel>>? _subscription;
  StreamSubscription<List<ResponderModel>>? _partnerSubscription;
  StreamSubscription<List<ActiveAssignment>>? _assignmentSubscription;

  @override
  ResponderAssignmentState build() {
    ref.onDispose(() {
      _subscription?.cancel();
      _partnerSubscription?.cancel();
      _assignmentSubscription?.cancel();
    });

    // Repository changed (e.g. sign-out): drop any live subscription.
    _subscription?.cancel();
    _subscription = null;
    _partnerSubscription?.cancel();
    _partnerSubscription = null;
    _assignmentSubscription?.cancel();
    _assignmentSubscription = null;

    _repository = ref.watch(responderAssignmentRepositoryProvider);

    return const ResponderAssignmentState();
  }

  /// Starts (or restarts) the live list of *available* responders and
  /// resets selection/search/page/error for a fresh dialog session.
  void watchAvailableResponders() {
    final repository = _repository;

    if (repository == null) {
      state = const ResponderAssignmentState(
        errorMessage: 'No repository available.',
      );
      return;
    }

    _subscription?.cancel();

    state = const ResponderAssignmentState(isLoading: true);

    _subscription = repository.watchAvailableResponders().listen(
      (responders) {
        // If the selected responder was just dispatched elsewhere they drop
        // out of this list — clear the selection so they can't be submitted.
        final selected = state.selectedResponderId;
        final stillAvailable =
            selected != null && responders.any((r) => r.id == selected);

        state = state.copyWith(
          responders: responders,
          isLoading: false,
          selectedResponderId: stillAvailable ? selected : null,
        );
      },
      onError: (Object error) {
        state = state.copyWith(
          isLoading: false,
          errorMessage: 'Failed to load available responders.',
        );
      },
    );
  }

  /// Starts the live list of partner officers that can be paired (police
  /// buddy system). Call AFTER [watchAvailableResponders], which resets the
  /// whole state. Does nothing visible for non-police dispatchers (the
  /// repository emits an empty list).
  void watchAvailablePartners() {
    final repository = _repository;

    if (repository == null) return;

    _partnerSubscription?.cancel();

    _partnerSubscription = repository.watchAvailablePartners().listen(
      (partners) {
        // A partner paired elsewhere in the meantime drops out of the list:
        // clear the selection so they can't be submitted.
        final selected = state.selectedPartnerId;
        final stillAvailable =
            selected != null && partners.any((p) => p.id == selected);

        state = state.copyWith(
          partners: partners,
          selectedPartnerId: stillAvailable ? selected : null,
        );
      },
      onError: (Object error) {
        state = state.copyWith(
          errorMessage: 'Failed to load available partner officers.',
        );
      },
    );
  }

  /// Starts the live list of responders already working another report, who
  /// can be moved to this one. Call AFTER [watchAvailableResponders], which
  /// resets the whole state.
  void watchReassignable() {
    final repository = _repository;

    if (repository == null) return;

    _assignmentSubscription?.cancel();

    _assignmentSubscription = repository.watchReassignableAssignments().listen(
      (assignments) {
        state = state.copyWith(assignments: assignments);
      },
      onError: (Object error) {
        state = state.copyWith(
          errorMessage: 'Failed to load responders on other incidents.',
        );
      },
    );
  }

  /// Picks the partner to pair, or null to dispatch solo.
  void selectPartner(String? partnerId) {
    if (partnerId != null && !state.partners.any((p) => p.id == partnerId)) {
      return;
    }

    state = state.copyWith(selectedPartnerId: partnerId, errorMessage: null);
  }

  /// Keeps the dispatcher's typed instructions in state so they survive a
  /// rebuild and are sent with [dispatchSelected].
  void setDispatchNote(String note) {
    state = state.copyWith(dispatchNote: note);
  }

  /// Only cancels the subscriptions. Deliberately does not touch `state`:
  /// it is called from a widget's dispose(), where modifying a provider
  /// is not allowed. The next watchAvailableResponders() resets the state.
  void stopWatching() {
    _subscription?.cancel();
    _subscription = null;
    _partnerSubscription?.cancel();
    _partnerSubscription = null;
    _assignmentSubscription?.cancel();
    _assignmentSubscription = null;
  }

  /// A new search always starts from the first page, so the dispatcher is
  /// never left on a page that no longer exists for the filtered list.
  void setSearchQuery(String query) {
    state = state.copyWith(searchQuery: query, currentPage: 0);
  }

  /// Jumps to [page] (zero-based). The upper bound is enforced by
  /// availableRespondersPageProvider, which clamps to the last page, and
  /// the dialog disables Next on the last page.
  void setPage(int page) {
    final target = page < 0 ? 0 : page;
    if (target == state.currentPage) return;

    state = state.copyWith(currentPage: target);
  }

  void selectResponder(String responderId) {
    final isAvailable = state.responders.any((r) => r.id == responderId);

    // Busy responders aren't in the list, but guard anyway.
    if (!isAvailable) return;

    state = state.copyWith(
      selectedResponderId: responderId,
      // One or the other: a single responder replaces a picked team.
      selectedTeamId: null,
      errorMessage: null,
    );
  }

  /// Picks the team to assign (null = none). Clears any picked responder and
  /// partner: a team is sent through its leader, on its own.
  void selectTeam(String? teamId) {
    state = state.copyWith(
      selectedTeamId: teamId,
      selectedResponderId: null,
      selectedPartnerId: null,
      errorMessage: null,
    );
  }

  /// Drops both picks, e.g. when the dispatcher flips between assigning one
  /// responder and assigning a team.
  void clearSelection() {
    state = state.copyWith(
      selectedTeamId: null,
      selectedResponderId: null,
      selectedPartnerId: null,
      errorMessage: null,
    );
  }

  /// Dispatches the currently selected responder to [reportId].
  /// Records `state.errorMessage` and rethrows on failure so callers can
  /// `await` and reflect success/failure.
  Future<void> dispatchSelected(String reportId) async {
    final repository = _repository;

    if (repository == null) {
      const message = 'No repository available.';
      state = state.copyWith(errorMessage: message);
      throw StateError(message);
    }

    final responderId = state.selectedResponderId;

    if (responderId == null) {
      const message = 'Select a responder first.';
      state = state.copyWith(errorMessage: message);
      throw StateError(message);
    }

    state = state.copyWith(isSubmitting: true, errorMessage: null);

    try {
      await repository.dispatchResponder(
        reportId: reportId,
        responderId: responderId,
        partnerId: state.selectedPartnerId,
        dispatchNote: state.dispatchNote,
      );

      state = state.copyWith(
        isSubmitting: false,
        selectedResponderId: null,
        selectedPartnerId: null,
        dispatchNote: '',
      );

    } catch (e) {
      state = state.copyWith(
        isSubmitting: false,
        errorMessage: _dispatchErrorMessage(e),
      );
      rethrow;
    }
  }

  /// Assigns the currently selected team to [reportId]: its leader becomes
  /// the assignee and the team is recorded with them, in one update. Records
  /// `state.errorMessage` and rethrows on failure, like [dispatchSelected].
  Future<void> dispatchSelectedTeam(String reportId) async {
    final repository = _repository;

    if (repository == null) {
      const message = 'No repository available.';
      state = state.copyWith(errorMessage: message);
      throw StateError(message);
    }

    final teamId = state.selectedTeamId;

    if (teamId == null) {
      const message = 'Select a team first.';
      state = state.copyWith(errorMessage: message);
      throw StateError(message);
    }

    state = state.copyWith(isSubmitting: true, errorMessage: null);

    try {
      await repository.dispatchTeam(
        reportId: reportId,
        teamId: teamId,
        dispatchNote: state.dispatchNote,
      );

      state = state.copyWith(
        isSubmitting: false,
        selectedTeamId: null,
        dispatchNote: '',
      );
    } catch (e) {
      state = state.copyWith(
        isSubmitting: false,
        errorMessage: _dispatchErrorMessage(e),
      );
      rethrow;
    }
  }

  /// Moves [assignment]'s responder (with their partner)
  /// from the report they are on to [toReportId], atomically. The note typed
  /// in the dialog goes on the new report. Records `state.errorMessage` and
  /// rethrows on failure, like [dispatchSelected].
  Future<void> reassignToReport({
    required ActiveAssignment assignment,
    required String toReportId,
  }) async {
    final repository = _repository;

    if (repository == null) {
      const message = 'No repository available.';
      state = state.copyWith(errorMessage: message);
      throw StateError(message);
    }

    state = state.copyWith(isSubmitting: true, errorMessage: null);

    try {
      await repository.dispatchResponder(
        reportId: toReportId,
        responderId: assignment.responderId,
        fromReportId: assignment.reportId,
        // The buddy goes along.
        partnerId: assignment.partnerId.isEmpty ? null : assignment.partnerId,
        dispatchNote: state.dispatchNote,
      );

      state = state.copyWith(
        isSubmitting: false,
        selectedResponderId: null,
        selectedPartnerId: null,
        dispatchNote: '',
      );

    } catch (e) {
      state = state.copyWith(
        isSubmitting: false,
        errorMessage: _dispatchErrorMessage(e),
      );
      rethrow;
    }
  }

  String _dispatchErrorMessage(Object error) {
    if (error is TeamUnavailableException) {
      return '${error.message} Pick another team.';
    }
    if (error is ResponderUnavailableException) {
      return '${error.message} Pick another responder.';
    }
    if (error is PartnerUnavailableException) {
      return '${error.message} Pick another partner or dispatch without one.';
    }
    if (error is ReportAlreadyDispatchedException) {
      return error.message;
    }
    return 'Failed to dispatch responder.';
  }
}