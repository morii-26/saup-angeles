import 'package:firebase_core/firebase_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/models/admin/emergency_service_model.dart';
import '/providers/admin/emergency_service_provider.dart';
import '/repositories/admin/emergency_service_repository.dart';
import '/state/admin/emergency_service_state.dart';

class EmergencyServiceViewModel extends Notifier<EmergencyServiceState> {
  @override
  EmergencyServiceState build() => const EmergencyServiceState();

  void clearError() {
    state = state.copyWith(errorMessage: null);
  }

  /// Creates ([isNew], under the admin's custom [EmergencyServiceModel.id])
  /// or updates a service. Returns the Station ID on success, or null after
  /// setting the error.
  Future<String?> save(
    EmergencyServiceModel service, {
    required bool isNew,
  }) async {
    state = state.copyWith(isSaving: true, errorMessage: null);

    try {
      final repo = ref.read(emergencyServiceRepositoryProvider);
      final String id;

      if (isNew) {
        id = await repo.create(service);
      } else {
        await repo.update(service);
        id = service.id;
      }

      state = state.copyWith(isSaving: false);
      return id;
    } on StationIdTakenException catch (e) {
      state = state.copyWith(
        isSaving: false,
        errorMessage:
            'The Document ID "${e.id}" is already used by another service. '
            'Choose a different one.',
      );
      return null;
    } on FirebaseException catch (e) {
      state = state.copyWith(isSaving: false, errorMessage: _message(e));
      return null;
    } catch (e) {
      state = state.copyWith(
        isSaving: false,
        errorMessage: e is StateError
            ? e.message
            : 'Could not save the service. Try again.',
      );
      return null;
    }
  }

  /// Returns an error message, or null on success.
  Future<String?> setActive(String id, bool isActive) async {
    try {
      await ref.read(emergencyServiceRepositoryProvider).setActive(id, isActive);
      return null;
    } on FirebaseException catch (e) {
      return _message(e);
    } catch (_) {
      return 'Could not update the status. Try again.';
    }
  }

  String _message(FirebaseException e) {
    switch (e.code) {
      case 'permission-denied':
        return 'You do not have permission to change emergency services.';
      case 'unavailable':
        return 'The server could not be reached. Try again.';
      case 'not-found':
        return 'This service no longer exists.';
      default:
        return e.message ?? 'Could not save the service.';
    }
  }
}
