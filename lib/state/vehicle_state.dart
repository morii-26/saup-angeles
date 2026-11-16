import '../models/vehicle_model.dart';

class VehicleState {
  final List<VehicleModel> vehicles;

  /// True until the first snapshot arrives.
  final bool isLoading;

  /// A vehicle write is running; dialogs disable their buttons meanwhile.
  final bool isBusy;

  /// Set when the live list itself failed (not a failed write).
  final String? loadError;

  const VehicleState({
    this.vehicles = const [],
    this.isLoading = false,
    this.isBusy = false,
    this.loadError,
  });

  VehicleState copyWith({
    List<VehicleModel>? vehicles,
    bool? isLoading,
    bool? isBusy,
    Object? loadError = _noChange,
  }) {
    return VehicleState(
      vehicles: vehicles ?? this.vehicles,
      isLoading: isLoading ?? this.isLoading,
      isBusy: isBusy ?? this.isBusy,
      loadError: identical(loadError, _noChange)
          ? this.loadError
          : loadError as String?,
    );
  }
}

const _noChange = Object();
