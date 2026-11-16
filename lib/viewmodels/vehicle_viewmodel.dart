import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/enum/vehicle_type.dart';
import '/models/vehicle_model.dart';
import '/providers/vehicle_repository_provider.dart';
import '/repositories/vehicle_repository.dart';
import '/state/vehicle_state.dart';

/// Vehicle management for the Dispatcher Dashboard.
///
/// Every action returns null on success, or a plain-language message for the
/// dispatcher when it was refused or failed, so dialogs can show it inline
/// (same convention as TeamViewModel).
class VehicleViewModel extends Notifier<VehicleState> {
  VehicleRepository? _repository;
  StreamSubscription<List<VehicleModel>>? _subscription;
  bool _disposed = false;

  @override
  VehicleState build() {
    _repository = ref.watch(vehicleRepositoryProvider);
    _disposed = false;

    ref.onDispose(() {
      _disposed = true;
      _subscription?.cancel();
      _subscription = null;
    });

    if (_repository != null) {
      Future.microtask(_listen);
    }

    return VehicleState(isLoading: _repository != null);
  }

  void _listen() {
    final repository = _repository;

    if (repository == null || _subscription != null || _disposed) return;

    _subscription = repository.watchVehicles().listen(
      (vehicles) {
        state = state.copyWith(
          vehicles: vehicles,
          isLoading: false,
          loadError: null,
        );
      },
      onError: (Object error, StackTrace stack) {
        debugPrint('[VEHICLES] live list failed: $error');

        state = state.copyWith(
          isLoading: false,
          loadError: 'Could not load vehicles. Check your connection.',
        );
      },
    );
  }

  //--------------------------------------------------------------------------
  // INPUT RULES
  //--------------------------------------------------------------------------

  /// Plates are stored upper-case with single spaces, so "abc  1234" and
  /// "ABC 1234" are the same plate.
  static String normalizePlate(String value) =>
      value.trim().replaceAll(RegExp(r'\s+'), ' ').toUpperCase();

  static String normalizeName(String value) =>
      value.trim().replaceAll(RegExp(r'\s+'), ' ');

  static final _platePattern = RegExp(r'^[A-Z0-9][A-Z0-9 -]{1,14}$');

  static String? validatePlate(String? value) {
    final plate = normalizePlate(value ?? '');

    if (plate.isEmpty) return 'Enter the plate number.';

    if (!_platePattern.hasMatch(plate)) {
      return 'Use 2 to 15 letters, numbers, spaces or dashes.';
    }

    return null;
  }

  static String? validateName(String? value) {
    final name = normalizeName(value ?? '');

    if (name.length < 2) return 'Enter a vehicle name (at least 2 characters).';
    if (name.length > 50) return 'Vehicle name must be 50 characters or fewer.';

    return null;
  }

  //--------------------------------------------------------------------------
  // ACTIONS
  //--------------------------------------------------------------------------

  Future<String?> createVehicle({
    required String plateNumber,
    required String vehicleName,
    required VehicleType? type,
  }) {
    final invalid = _validate(plateNumber, vehicleName, type);

    if (invalid != null) return Future.value(invalid);

    return _run(
      (repo) => repo.createVehicle(
        plateNumber: normalizePlate(plateNumber),
        vehicleName: normalizeName(vehicleName),
        type: type!,
      ),
      'Could not add the vehicle. Please try again.',
    );
  }

  Future<String?> updateVehicle(
    String vehicleId, {
    required String plateNumber,
    required String vehicleName,
    required VehicleType? type,
  }) {
    final invalid = _validate(plateNumber, vehicleName, type);

    if (invalid != null) return Future.value(invalid);

    return _run(
      (repo) => repo.updateVehicle(
        vehicleId,
        plateNumber: normalizePlate(plateNumber),
        vehicleName: normalizeName(vehicleName),
        type: type!,
      ),
      'Could not save the vehicle. Please try again.',
    );
  }

  Future<String?> deleteVehicle(String vehicleId) {
    return _run(
      (repo) => repo.deleteVehicle(vehicleId),
      'Could not delete the vehicle. Please try again.',
    );
  }

  /// [vehicleId] null = take the responder off their vehicle.
  Future<String?> assignResponder(String responderId, {String? vehicleId}) {
    return _run(
      (repo) => repo.assignResponder(responderId, vehicleId: vehicleId),
      'Could not update the vehicle. Please try again.',
    );
  }

  String? _validate(String plate, String name, VehicleType? type) {
    return validatePlate(plate) ??
        validateName(name) ??
        (type == null ? 'Choose a vehicle type.' : null);
  }

  Future<String?> _run(
    Future<void> Function(VehicleRepository repository) action,
    String failureMessage,
  ) async {
    final repository = _repository;

    if (repository == null) return 'No authenticated dispatcher.';

    if (state.isBusy) return 'Please wait for the current change to finish.';

    state = state.copyWith(isBusy: true);

    try {
      await action(repository);

      return null;
    } on VehicleChangeException catch (e) {
      return e.message;
    } catch (e) {
      debugPrint('[VEHICLES] write failed: $e');

      return failureMessage;
    } finally {
      // The dispatcher may have signed out while the write was in flight.
      if (!_disposed) state = state.copyWith(isBusy: false);
    }
  }
}
