import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/state/dispatch_state.dart';
import '/models/responder_credentials.dart';
import '/models/responder_model.dart';
import '../enum/responder_role.dart';
import '/enum/emergency_type.dart';
import '/repositories/dispatch_repository.dart';
import '/providers/repository_provider.dart';
import '/providers/auth_provider.dart';
import '/utils/duty_guard.dart';
import '/utils/responder_role_mapping.dart';

class DispatchViewModel extends Notifier<DispatchState> {
  DispatchRepository? _repository;
  StreamSubscription<List<ResponderModel>>? _subscription;
  bool _disposed = false;

  @override
  DispatchState build() {
    _repository = ref.watch(dispatchRepositoryProvider);

    // The listener lives and dies with this notifier (it is rebuilt when the
    // signed-in dispatcher changes).
    _disposed = false;

    ref.onDispose(() {
      _disposed = true;
      _subscription?.cancel();
      _subscription = null;
    });

    if (_repository != null) {
      Future.microtask(loadResponders);
    }

    return const DispatchState();
  }

  //--------------------------------------------------------------------------
  // LOAD RESPONDERS
  //--------------------------------------------------------------------------

  /// Starts the live listener (once). The Responders tab then follows
  /// Firestore by itself: availability flips from another dispatcher, a
  /// dispatch or the end of a response show up without a refresh. The calls to
  /// this method after a create / edit / activate are harmless: the listener is
  /// already running and the change arrives through it.
  Future<void> loadResponders() async {
    final repository = _repository;

    if (repository == null) {
      state = state.copyWith(isLoading: false, responders: []);
      return;
    }

    if (_subscription != null) return;

    state = state.copyWith(isLoading: true, responders: []);

    _subscription = repository.watchResponders().listen(
      (responders) {
        state = state.copyWith(isLoading: false, responders: responders);
      },
      onError: (Object error, StackTrace stack) {
        debugPrint('[RESPONDERS] live list failed: $error');

        state = state.copyWith(isLoading: false);
      },
    );
  }

  //--------------------------------------------------------------------------
  // DUTY (On Duty <-> Off Duty)
  //--------------------------------------------------------------------------

  /// Flips one responder's duty status. Returns null on success, or a message
  /// for the dispatcher when it was refused or failed. The switch is disabled
  /// for that row while this runs, and the new value arrives through the live
  /// listener (no manual reload).
  Future<String?> setDuty(
    ResponderModel responder, {
    required bool isOnDuty,
  }) async {
    final repository = _repository;

    if (repository == null) return 'No authenticated dispatcher.';

    // Checked here as well as in the table, so a stale row can't write.
    if (!responder.isActive) {
      return 'This account is inactive. Activate it first.';
    }

    if (responder.isOnIncident) {
      return 'This responder is on an incident. Their duty status can be '
          'changed when the response ends.';
    }

    // Business rule: the last On Duty responder of the station can't be
    // switched off. Checked against the live list, so it holds for any
    // caller and for a stale row.
    if (!isOnDuty && wouldLeaveNoOneOnDuty(responder, state.responders)) {
      return kLastOnDutyMessage;
    }

    if (state.availabilityBusy.contains(responder.id)) return null;

    state = state.copyWith(
      availabilityBusy: {...state.availabilityBusy, responder.id},
    );

    try {
      await repository.setResponderDuty(
        responder.id,
        isOnDuty: isOnDuty,
      );

      return null;
    } on AvailabilityChangeException catch (e) {
      return e.message;
    } catch (e) {
      debugPrint('[RESPONDERS] availability write failed: $e');

      return 'Could not update ${responder.fullName}. Check your connection '
          'and try again.';
    } finally {
      // The dispatcher may have signed out while the write was in flight.
      if (!_disposed) {
        state = state.copyWith(
          availabilityBusy: {...state.availabilityBusy}..remove(responder.id),
        );
      }
    }
  }

  //--------------------------------------------------------------------------
  // CREATE
  //--------------------------------------------------------------------------

  /// Null for a non-loginable responder: there are no credentials to show.
  Future<ResponderCredentials?> addResponder(
    ResponderModel responder, {
    String? temporaryPassword,
  }) async {
    final repository = _repository;

    if (repository == null) {
      const message = 'No authenticated dispatcher.';
      state = state.copyWith(errorMessage: message);
      throw Exception(message);
    }

    final dispatcher = ref.read(currentDispatcherProvider);

    if (dispatcher == null) {
      const message = 'No authenticated dispatcher.';
      state = state.copyWith(errorMessage: message);
      throw Exception(message);
    }

    final allowedRoles = allowedResponderRolesFor(dispatcher.department);

    if (!allowedRoles.contains(responder.role)) {
      final message =
          '${responder.role.displayName} is not permitted for your department.';
      state = state.copyWith(errorMessage: message);
      throw Exception(message);
    }

    try {
      final credentials = await repository.addResponder(
        responder,
        temporaryPassword: temporaryPassword,
      );
      await loadResponders();
      state = state.copyWith(errorMessage: null);

      return credentials;
    } catch (e) {
      // Only the exception text is stored; credentials never reach state.
      state = state.copyWith(errorMessage: 'Failed to create responder: $e');
      rethrow;
    }
  }

  //--------------------------------------------------------------------------
  // CREATE PARTNER OFFICER (police buddy system)
  //--------------------------------------------------------------------------

  /// Adds a non-login partner profile. The server enforces police-only and
  /// copies the dispatcher's station; the checks here just fail fast.
  Future<void> addPartnerOfficer(ResponderModel partner) async {
    final repository = _repository;
    final dispatcher = ref.read(currentDispatcherProvider);

    if (repository == null || dispatcher == null) {
      const message = 'No authenticated dispatcher.';
      state = state.copyWith(errorMessage: message);
      throw Exception(message);
    }

    if (dispatcher.department != EmergencyType.police) {
      const message = 'Only police dispatchers can add partner officers.';
      state = state.copyWith(errorMessage: message);
      throw Exception(message);
    }

    try {
      await repository.addPartnerOfficer(partner);
      await loadResponders();
      state = state.copyWith(errorMessage: null);
    } catch (e) {
      state = state.copyWith(errorMessage: 'Failed to add partner officer: $e');
      rethrow;
    }
  }

  //--------------------------------------------------------------------------
  // UPDATE
  //--------------------------------------------------------------------------

  Future<void> updateResponder(ResponderModel responder) async {
    final repository = _repository;

    if (repository == null) {
      const message = 'No authenticated dispatcher.';
      state = state.copyWith(errorMessage: message);
      throw Exception(message);
    }

    try {
      await repository.updateResponder(responder);
      await loadResponders();
      state = state.copyWith(errorMessage: null);
    } catch (e) {
      state = state.copyWith(errorMessage: 'Failed to update responder: $e');
      rethrow;
    }
  }

  //--------------------------------------------------------------------------
  // DEACTIVATE
  //--------------------------------------------------------------------------

  /// Asks the repository (fresh data) whether this responder may be
  /// deactivated. null = yes. A failure to find out is thrown, never read as
  /// "yes".
  Future<DeactivationBlock?> checkDeactivation(String responderId) async {
    final repository = _repository;

    if (repository == null) throw Exception('No authenticated dispatcher.');

    return repository.checkDeactivation(responderId);
  }

  Future<void> deactivateResponder(String responderId) async {
    final repository = _repository;

    if (repository == null) {
      const message = 'No authenticated dispatcher.';
      state = state.copyWith(errorMessage: message);
      throw Exception(message);
    }

    try {
      await repository.deactivateResponder(responderId);
      await loadResponders();
      state = state.copyWith(errorMessage: null);
    } on DeactivationBlockedException {
      // Not a failure: the guard said no. The caller explains why.
      rethrow;
    } catch (e) {
      state = state.copyWith(errorMessage: 'Failed to deactivate responder: $e');
      rethrow;
    }
  }

  //--------------------------------------------------------------------------
  // ACTIVATE
  //--------------------------------------------------------------------------

  Future<void> activateResponder(String id) async {
    final repository = _repository;

    if (repository == null) {
      const message = 'No authenticated dispatcher.';
      state = state.copyWith(errorMessage: message);
      throw Exception(message);
    }

    try {
      await repository.activateResponder(id);
      await loadResponders();
      state = state.copyWith(errorMessage: null);
    } catch (e) {
      state = state.copyWith(errorMessage: 'Failed to activate responder: $e');
      rethrow;
    }
  }

  //--------------------------------------------------------------------------
  // SEARCH
  //--------------------------------------------------------------------------

  void search(String query) {
    state = state.copyWith(searchQuery: query);
  }

  //--------------------------------------------------------------------------
  // FILTER BY ROLE
  //--------------------------------------------------------------------------

  void filterByRole(ResponderRole? role) {
    // Defensive check: even though the View only offers department-allowed
    // roles in the dropdown, the ViewModel doesn't trust that blindly (same
    // posture as addResponder). Silently ignores an out-of-department role
    // rather than throwing, since this is a filter action, not a write.
    if (role != null) {
      final dispatcher = ref.read(currentDispatcherProvider);
      final allowedRoles = dispatcher == null
          ? <ResponderRole>[]
          : allowedResponderRolesFor(dispatcher.department);

      if (!allowedRoles.contains(role)) {
        return;
      }
    }

    state = state.copyWith(selectedRole: role);
  }

  //--------------------------------------------------------------------------
  // FILTER BY STATUS
  //--------------------------------------------------------------------------

  void filterByStatus(bool? activeOnly) {
    state = state.copyWith(activeOnly: activeOnly);
  }

  //--------------------------------------------------------------------------
  // FILTER BY ACCOUNT TYPE (accounts vs partner officers)
  //--------------------------------------------------------------------------

  void filterByAccountType(ResponderAccountFilter? filter) {
    state = state.copyWith(accountFilter: filter);
  }

  //--------------------------------------------------------------------------
  // CLEAR FILTERS
  //--------------------------------------------------------------------------

  void clearFilters() {
    state = state.copyWith(
      searchQuery: '',
      selectedRole: null,
      activeOnly: null,
      accountFilter: null,
    );
  }

  //--------------------------------------------------------------------------
  // SORT RESPONDERS
  //--------------------------------------------------------------------------

  void sortResponders(int columnIndex, bool ascending) {
    state = state.copyWith(
      sortColumnIndex: columnIndex,
      sortAscending: ascending,
    );
  }
}